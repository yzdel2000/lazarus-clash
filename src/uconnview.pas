unit uconnview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx, umodel, ucore, ubaseview;

type
  TConnectionsView = class(TBaseView)
  private
    FCore: TCoreManager;
    FSnap: TConnSnapshot;
    FScrollRow: Integer;
    FMaxScrollRow: Integer;
    FOnNotify: TViewNotifyEvent;
    procedure CloseOne(const AId: string);
    procedure CloseAll;
  protected
    procedure Paint; override;
    procedure DoRegionClick(Index: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AttachCore(ACore: TCoreManager);
    procedure SetSnapshot(const S: TConnSnapshot);
    procedure Clear;
    property OnNotify: TViewNotifyEvent read FOnNotify write FOnNotify;
  end;

implementation

constructor TConnectionsView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FillChar(FSnap, SizeOf(FSnap), 0);
  FScrollRow := 0;
  FMaxScrollRow := 0;
end;

procedure TConnectionsView.AttachCore(ACore: TCoreManager);
begin
  FCore := ACore;
end;

procedure TConnectionsView.SetSnapshot(const S: TConnSnapshot);
begin
  FSnap := S;
  if FScrollRow > FMaxScrollRow then FScrollRow := FMaxScrollRow;
  if FScrollRow < 0 then FScrollRow := 0;
  Invalidate;
end;

procedure TConnectionsView.Clear;
begin
  FillChar(FSnap, SizeOf(FSnap), 0);
  FScrollRow := 0;
  FMaxScrollRow := 0;
  FHoverRegion := -1;
  Invalidate;
end;

procedure TConnectionsView.CloseOne(const AId: string);
var
  Status, I, J: Integer;
  Resp: string;
  Tmp: TConnInfo;
begin
  if FCore = nil then Exit;
  if not FCore.ApiCall('DELETE', '/connections/' + UrlEncode(AId), '', Status, Resp, 3000) then
  begin
    if Assigned(FOnNotify) then FOnNotify('关闭连接失败：' + Resp, lkError);
    Exit;
  end;
  if (Status = 204) or (Status = 200) then
  begin
    for I := 0 to High(FSnap.Items) do
      if FSnap.Items[I].Id = AId then
      begin
        for J := I to High(FSnap.Items) - 1 do
          FSnap.Items[J] := FSnap.Items[J + 1];
        SetLength(FSnap.Items, Length(FSnap.Items) - 1);
        Break;
      end;
    Tmp.Id := '';
    Invalidate;
  end
  else if Assigned(FOnNotify) then
    FOnNotify('关闭连接失败（HTTP ' + IntToStr(Status) + '）', lkError);
end;

procedure TConnectionsView.CloseAll;
var
  Status: Integer;
  Resp: string;
begin
  if FCore = nil then Exit;
  if not FCore.ApiCall('DELETE', '/connections', '', Status, Resp, 3000) then
  begin
    if Assigned(FOnNotify) then FOnNotify('关闭全部连接失败：' + Resp, lkError);
    Exit;
  end;
  if (Status = 204) or (Status = 200) then
  begin
    SetLength(FSnap.Items, 0);
    FScrollRow := 0;
    Invalidate;
  end
  else if Assigned(FOnNotify) then
    FOnNotify('关闭全部连接失败（HTTP ' + IntToStr(Status) + '）', lkError);
end;

procedure TConnectionsView.DoRegionClick(Index: Integer);
var
  R: TViewRegion;
begin
  if Index < 0 then Exit;
  if Index > High(FRegions) then Exit;
  R := FRegions[Index];
  if R.Action = 1 then CloseOne(R.Param)
  else if R.Action = 2 then CloseAll;
end;

function TConnectionsView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  Step: Integer;
begin
  Result := False;
  if FMaxScrollRow <= 0 then Exit;
  Step := WheelDelta div 120;
  if Step = 0 then
  begin
    if WheelDelta > 0 then Step := 1 else Step := -1;
  end;
  Step := Step * 2;
  FScrollRow := ClampInt(FScrollRow - Step, 0, FMaxScrollRow);
  FHoverRegion := -1;
  Invalidate;
  Result := True;
end;

procedure TConnectionsView.Paint;
const
  RowH = 54;
  RowGap = 4;
var
  G: TGpGraphics;
  M, W, TopY, ToolbarH, StatsY, StatsH, HeadY, HeadH, RowTop, RowLimit: Integer;
  TblX, TblW, ColHostX, ColNetX, ColRuleX, ColChainX, ColTrafficX, ColCloseX: Integer;
  ColHostW, ColNetW, ColRuleW, ColChainW, ColTrafficW, StatW: Integer;
  N, VisibleRows, SlotH, I, J, RowY, Idx: Integer;
  R, RowR, BtnR, CloseR: TRect;
  IsHover, IsRunning, CanClose: Boolean;
  Summary, HelperText, Sub, RuleTxt, NetTxt: string;
  Bg, Fg, Accent, Soft: TColor;
  Count: Integer;

  procedure DrawStat(const AX: Integer; const ATitle, AValue: string; AAccent: TColor);
  var
    GG: TGpGraphics;
  begin
    GG := GfxBegin(Canvas);
    if GG <> nil then
    begin
      FillRoundRect(GG, AX, StatsY, StatW, StatsH, DIP(14), COL_SURFACE);
      DrawRoundRect(GG, AX, StatsY, StatW - 1, StatsH - 1, DIP(14), 1, COL_BORDER_SOFT);
      FillRoundRect(GG, AX + DIP(18), StatsY + DIP(17), DIP(3), DIP(16), DIP(2), AAccent);
      GfxEnd(GG);
    end;
    DrawTextAt(Canvas, AX + DIP(30), StatsY + DIP(13), StatW - DIP(44), DIP(22), ATitle, 9, False, COL_SUBTEXT);
    DrawTextAt(Canvas, AX + DIP(18), StatsY + DIP(42), StatW - DIP(36), DIP(32), AValue, 16, True, COL_TEXT);
  end;

begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  ClearRegions;
  if FCore = nil then Exit;

  M := DIP(28);
  W := Width - 2 * M;
  if W < DIP(320) then Exit;
  TopY := DIP(10);
  ToolbarH := DIP(36);
  IsRunning := FCore.Running;
  N := Length(FSnap.Items);

  // toolbar summary
  Summary := Format('活动连接 %d 条', [N]);
  DrawTextAt(Canvas, M, TopY, DIP(160), ToolbarH, Summary, 11, True, COL_TEXT);
  Canvas.Font.Name := UiFontName;
  Canvas.Font.Size := 11;
  Canvas.Font.Style := [fsBold];
  I := Canvas.TextWidth(Summary);
  HelperText := '实时会话 · 支持单条关闭或全部关闭';
  DrawTextAt(Canvas, M + I + DIP(14), TopY, W - I - DIP(160), ToolbarH, HelperText, 9, False, COL_MUTED);

  // close all button
  BtnR.Left := M + W - DIP(112);
  BtnR.Top := TopY;
  BtnR.Right := M + W;
  BtnR.Bottom := TopY + DIP(36);
  CanClose := IsRunning and (N > 0);
  if CanClose then
  begin
    Idx := Length(FRegions);
    AddRegion(BtnR.Left, BtnR.Top, BtnR.Right, BtnR.Bottom, 2, 0, 0);
    IsHover := FHoverRegion = Idx;
  end
  else
  begin
    IsHover := False;
    Idx := -1;
  end;
  if not CanClose then
  begin
    Bg := COL_SURFACE;
    Fg := COL_MUTED;
  end
  else if IsHover then
  begin
    Bg := COL_RED;
    Fg := COL_WHITE;
  end
  else
  begin
    Bg := COL_RED_SOFT;
    Fg := COL_RED;
  end;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, BtnR.Left, BtnR.Top, BtnR.Right - BtnR.Left, BtnR.Bottom - BtnR.Top, DIP(10), Bg);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, BtnR.Left, BtnR.Top, BtnR.Right - BtnR.Left, BtnR.Bottom - BtnR.Top, '关闭全部', 9, True, Fg, taCenter);

  // stats row
  StatsY := TopY + ToolbarH + DIP(10);
  StatsH := DIP(82);
  StatW := (W - 3 * DIP(14)) div 4;
  DrawStat(M, '下载总量', FormatBytes(FSnap.DownTotal), COL_TEAL);
  DrawStat(M + (StatW + DIP(14)), '上传总量', FormatBytes(FSnap.UpTotal), COL_AMBER);
  DrawStat(M + (StatW + DIP(14)) * 2, '活动连接', IntToStr(N), COL_ACCENT_TEXT);
  DrawStat(M + (StatW + DIP(14)) * 3, '内存占用', FormatBytes(FSnap.Memory), COL_PURPLE);

  // table columns
  TblX := M;
  TblW := W - DIP(10);
  ColHostX := TblX + DIP(16);
  ColHostW := Round(TblW * 0.34) - DIP(16);
  ColNetX := ColHostX + ColHostW + DIP(12);
  ColNetW := Round(TblW * 0.07);
  ColRuleX := ColNetX + ColNetW + DIP(8);
  ColRuleW := Round(TblW * 0.19) - DIP(8);
  ColChainX := ColRuleX + ColRuleW + DIP(10);
  ColChainW := Round(TblW * 0.20) - DIP(10);
  ColTrafficX := ColChainX + ColChainW + DIP(8);
  ColTrafficW := Round(TblW * 0.13);
  ColCloseX := TblX + TblW - DIP(38);

  // table header
  HeadY := StatsY + StatsH + DIP(14);
  HeadH := DIP(36);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, TblX, HeadY, TblW, HeadH, DIP(10), COL_SURFACE2);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, ColHostX, HeadY, ColHostW, HeadH, '主机 / 目标', 8, True, COL_SUBTEXT, taLeftJustify, UiFontName, tlCenter, True);
  DrawTextAt(Canvas, ColNetX, HeadY, ColNetW, HeadH, '网络', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColRuleX, HeadY, ColRuleW, HeadH, '规则', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColChainX, HeadY, ColChainW, HeadH, '链路', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColTrafficX, HeadY, ColTrafficW, HeadH, '流量', 8, True, COL_SUBTEXT);

  RowTop := HeadY + HeadH + DIP(6);
  RowLimit := Height - DIP(12);
  SlotH := DIP(RowH + RowGap);
  if RowLimit > RowTop then
    VisibleRows := (RowLimit - RowTop + DIP(RowGap)) div SlotH
  else
    VisibleRows := 0;
  if VisibleRows < 1 then VisibleRows := 1;
  FMaxScrollRow := N - VisibleRows;
  if FMaxScrollRow < 0 then FMaxScrollRow := 0;
  if FScrollRow > FMaxScrollRow then
  begin
    FScrollRow := FMaxScrollRow;
    Invalidate;
  end;
  if FScrollRow < 0 then FScrollRow := 0;

  if N = 0 then
  begin
    RowY := RowTop + (RowLimit - RowTop) div 2 - DIP(54);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillCircle(G, Width div 2, RowY + DIP(30), DIP(32), COL_SURFACE);
      GfxEnd(G);
    end;
    DrawIconAt(Canvas, Width div 2 - DIP(18), RowY + DIP(12), DIP(36), DIP(36), GLYPH_LINK, 17, COL_ACCENT_TEXT);
    DrawTextAt(Canvas, 0, RowY + DIP(72), Width, DIP(26), '暂无活动连接', 12, True, COL_TEXT, taCenter);
    DrawTextAt(Canvas, 0, RowY + DIP(100), Width, DIP(22), '开启系统代理并访问网络后，连接会显示在这里', 9, False, COL_SUBTEXT, taCenter);
  end
  else
  begin
    Count := 0;
    for I := FScrollRow to High(FSnap.Items) do
    begin
      if Count >= VisibleRows then Break;
      RowY := RowTop + Count * SlotH;
      Inc(Count);

      RowR.Left := TblX;
      RowR.Top := RowY;
      RowR.Right := TblX + TblW;
      RowR.Bottom := RowY + DIP(RowH);
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillRoundRect(G, RowR.Left, RowR.Top, RowR.Right - RowR.Left, RowR.Bottom - RowR.Top, DIP(10), COL_SURFACE);
        GfxEnd(G);
      end;

      // close button
      CloseR.Left := ColCloseX;
      CloseR.Top := RowY + (DIP(RowH) - DIP(28)) div 2;
      CloseR.Right := CloseR.Left + DIP(28);
      CloseR.Bottom := CloseR.Top + DIP(28);
      Idx := Length(FRegions);
      AddRegion(CloseR.Left - DIP(4), CloseR.Top - DIP(4), CloseR.Right + DIP(4), CloseR.Bottom + DIP(4), 1, I, 0, FSnap.Items[I].Id);
      IsHover := FHoverRegion = Idx;
      if IsHover then
      begin
        G := GfxBegin(Canvas);
        if G <> nil then
        begin
          FillRoundRect(G, CloseR.Left, CloseR.Top, DIP(28), DIP(28), DIP(8), COL_RED_SOFT);
          GfxEnd(G);
        end;
      end;
      if IsHover then Fg := COL_RED else Fg := COL_MUTED;
      DrawIconAt(Canvas, CloseR.Left, CloseR.Top, DIP(28), DIP(28), GLYPH_CANCEL, 8, Fg);

      // host + sub line
      DrawTextAt(Canvas, ColHostX, RowY + DIP(8), ColHostW - DIP(6), DIP(22), FSnap.Items[I].Host, 10, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
      Sub := FSnap.Items[I].Dest;
      if FSnap.Items[I].Process <> '' then
      begin
        if Sub <> '' then Sub := Sub + ' · ';
        Sub := Sub + FSnap.Items[I].Process;
      end;
      if FSnap.Items[I].ConnType <> '' then
      begin
        if Sub <> '' then Sub := Sub + ' · ';
        Sub := Sub + FSnap.Items[I].ConnType;
      end;
      if Sub = '' then Sub := '—';
      DrawTextAt(Canvas, ColHostX, RowY + DIP(29), ColHostW - DIP(6), DIP(18), Sub, 8, False, COL_MUTED, taLeftJustify, UiFontName, tlCenter, True);

      // network pill
      NetTxt := FSnap.Items[I].Network;
      if NetTxt = '' then NetTxt := '—';
      if NetTxt = 'TCP' then
      begin
        Accent := COL_ACCENT_TEXT;
        Soft := COL_ACCENT_SOFT;
      end
      else if NetTxt = 'UDP' then
      begin
        Accent := COL_PURPLE;
        Soft := COL_PURPLE_SOFT;
      end
      else
      begin
        Accent := COL_SUBTEXT;
        Soft := COL_SURFACE2;
      end;
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillRoundRect(G, ColNetX, RowY + (DIP(RowH) - DIP(22)) div 2, DIP(46), DIP(22), DIP(11), Soft);
        GfxEnd(G);
      end;
      DrawTextAt(Canvas, ColNetX, RowY + (DIP(RowH) - DIP(22)) div 2, DIP(46), DIP(22), NetTxt, 8, True, Accent, taCenter);

      // rule
      RuleTxt := FSnap.Items[I].Rule;
      if FSnap.Items[I].RulePayload <> '' then
      begin
        if RuleTxt <> '' then RuleTxt := RuleTxt + ': ';
        RuleTxt := RuleTxt + FSnap.Items[I].RulePayload;
      end;
      if RuleTxt = '' then RuleTxt := '—';
      DrawTextAt(Canvas, ColRuleX, RowY, ColRuleW, DIP(RowH), RuleTxt, 9, False, COL_SUBTEXT, taLeftJustify, UiFontName, tlCenter, True);

      // chain
      if FSnap.Items[I].Chains = '' then RuleTxt := '—' else RuleTxt := FSnap.Items[I].Chains;
      DrawTextAt(Canvas, ColChainX, RowY, ColChainW, DIP(RowH), RuleTxt, 9, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);

      // traffic
      DrawTextAt(Canvas, ColTrafficX, RowY + DIP(7), ColTrafficW, DIP(20), '↑ ' + FormatBytes(FSnap.Items[I].Upload), 8, False, COL_AMBER, taLeftJustify, UiFontName, tlCenter, True);
      DrawTextAt(Canvas, ColTrafficX, RowY + DIP(27), ColTrafficW, DIP(20), '↓ ' + FormatBytes(FSnap.Items[I].Download), 8, False, COL_TEAL, taLeftJustify, UiFontName, tlCenter, True);
    end;

    if FMaxScrollRow > 0 then
    begin
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        DrawScrollbar(G, Width - DIP(11), RowTop, RowLimit - RowTop, N * SlotH,
          VisibleRows * SlotH, FScrollRow * SlotH);
        GfxEnd(G);
      end;
    end;
  end;
  ValidateHover;
end;

end.
