unit uruleview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, StdCtrls, Math, Windows, LCLType,
  uutil, ugfx, umodel, ucore, ubaseview;

type
  TRuleView = class(TBaseView)
  private
    FCore: TCoreManager;
    FRules: TRuleArray;
    FFiltered: array of Integer;
    FSearch: TEdit;
    FSearchText: string;
    FScrollRow: Integer;
    FMaxScrollRow: Integer;
    FLoaded: Boolean;
    FError: string;
    procedure SearchChanged(Sender: TObject);
    procedure ApplyFilter;
  protected
    procedure Paint; override;
    procedure Resize; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AttachCore(ACore: TCoreManager);
    function Reload(out Err: string): Boolean;
    procedure Clear;
  end;

implementation

constructor TRuleView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLoaded := False;
  FScrollRow := 0;
  FMaxScrollRow := 0;
  FSearchText := '';
  FSearch := TEdit.Create(Self);
  FSearch.Parent := Self;
  FSearch.BorderStyle := bsNone;
  FSearch.Color := COL_SURFACE;
  FSearch.Font.Name := UiFontName;
  FSearch.Font.Size := 10;
  FSearch.Font.Color := COL_TEXT;
  FSearch.AutoSize := False;
  FSearch.TextHint := '搜索规则类型、内容或策略…';
  FSearch.OnChange := @SearchChanged;
  Resize;
end;

procedure TRuleView.Resize;
begin
  inherited Resize;
  if FSearch <> nil then
    FSearch.SetBounds(DIP(44), DIP(14), DIP(288), DIP(24));
end;

procedure TRuleView.AttachCore(ACore: TCoreManager);
begin
  FCore := ACore;
end;

procedure TRuleView.Clear;
begin
  SetLength(FRules, 0);
  SetLength(FFiltered, 0);
  FLoaded := False;
  FError := '';
  FScrollRow := 0;
  FMaxScrollRow := 0;
  Invalidate;
end;

procedure TRuleView.SearchChanged(Sender: TObject);
begin
  FSearchText := LowerCase(Trim(FSearch.Text));
  ApplyFilter;
  FScrollRow := 0;
  Invalidate;
end;

procedure TRuleView.ApplyFilter;
var
  I: Integer;
  Hay: string;
begin
  SetLength(FFiltered, 0);
  for I := 0 to High(FRules) do
  begin
    if FSearchText = '' then
    begin
      SetLength(FFiltered, Length(FFiltered) + 1);
      FFiltered[High(FFiltered)] := I;
    end
    else
    begin
      Hay := LowerCase(FRules[I].RuleType + ' ' + RuleTypeLabel(FRules[I].RuleType) + ' ' +
        FRules[I].Payload + ' ' + FRules[I].Proxy);
      if Pos(FSearchText, Hay) > 0 then
      begin
        SetLength(FFiltered, Length(FFiltered) + 1);
        FFiltered[High(FFiltered)] := I;
      end;
    end;
  end;
end;

function TRuleView.Reload(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FCore = nil then Exit;
  if not FCore.Running then
  begin
    Clear;
    Exit;
  end;
  Result := FCore.FetchRules(FRules, Err);
  if Result then
  begin
    FLoaded := True;
    FError := '';
  end
  else
  begin
    FLoaded := False;
    FError := Err;
  end;
  ApplyFilter;
  Invalidate;
end;

function TRuleView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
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
  Step := Step * 3;
  FScrollRow := ClampInt(FScrollRow - Step, 0, FMaxScrollRow);
  Invalidate;
  Result := True;
end;

procedure TRuleView.Paint;
const
  RowH = 42;
  RowGap = 4;
var
  G: TGpGraphics;
  M, W, ToolbarH, HeadY, HeadH, RowTop, RowLimit, SlotH: Integer;
  TblX, TblW, ColIdxX, ColIdxW, ColTypeX, ColTypeW, ColPayloadX, ColPayloadW: Integer;
  ColProxyX, ColProxyW, ColHitX, ColHitW: Integer;
  N, VisibleRows, Count, I, RowY, Idx, PW, TypeW: Integer;
  RR, RowR, R: TRect;
  Summary: string;
  Accent, Soft, Bg, Fg: TColor;
  RInfo: TRuleInfo;
  TypeTxt, PayloadTxt: string;
  SearchBox: TRect;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  ClearRegions;
  if FCore = nil then Exit;

  M := DIP(28);
  W := Width - 2 * M;
  if W < DIP(320) then Exit;
  ToolbarH := DIP(50);

  // search box background
  SearchBox.Left := M;
  SearchBox.Top := DIP(6);
  SearchBox.Right := M + DIP(340);
  SearchBox.Bottom := DIP(6) + DIP(38);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, SearchBox.Left, SearchBox.Top, SearchBox.Right - SearchBox.Left, SearchBox.Bottom - SearchBox.Top, DIP(10), COL_SURFACE);
    DrawRoundRect(G, SearchBox.Left, SearchBox.Top, SearchBox.Right - SearchBox.Left - 1, SearchBox.Bottom - SearchBox.Top - 1, DIP(10), 1, COL_BORDER);
    GfxEnd(G);
  end;
  DrawIconAt(Canvas, M + DIP(12), SearchBox.Top, DIP(22), SearchBox.Bottom - SearchBox.Top, GLYPH_SEARCH, 10, COL_MUTED);
  if FSearch.Parent = Self then
    FSearch.SetBounds(M + DIP(40), DIP(14), DIP(288), DIP(24));

  N := Length(FFiltered);
  Summary := Format('共 %d 条规则  ·  命中 %d 条', [Length(FRules), N]);
  DrawTextAt(Canvas, M + W - DIP(300), DIP(6), DIP(300), DIP(38), Summary, 9, False, COL_SUBTEXT, taRightJustify);

  // table columns
  TblX := M;
  TblW := W - DIP(10);
  ColIdxX := TblX + DIP(14);
  ColIdxW := DIP(42);
  ColTypeX := ColIdxX + ColIdxW + DIP(6);
  ColTypeW := DIP(112);
  ColProxyX := TblX + TblW - DIP(270);
  ColProxyW := DIP(180);
  ColHitX := TblX + TblW - DIP(82);
  ColHitW := DIP(66);
  ColPayloadX := ColTypeX + ColTypeW + DIP(10);
  ColPayloadW := ColProxyX - DIP(10) - ColPayloadX;

  HeadY := ToolbarH + DIP(8);
  HeadH := DIP(36);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, TblX, HeadY, TblW, HeadH, DIP(10), COL_SURFACE2);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, ColIdxX, HeadY, ColIdxW, HeadH, '#', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColTypeX, HeadY, ColTypeW, HeadH, '类型', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColPayloadX, HeadY, ColPayloadW, HeadH, '匹配内容', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColProxyX, HeadY, ColProxyW, HeadH, '策略', 8, True, COL_SUBTEXT);
  DrawTextAt(Canvas, ColHitX, HeadY, ColHitW, HeadH, '命中', 8, True, COL_SUBTEXT, taRightJustify);

  RowTop := HeadY + HeadH + DIP(6);
  RowLimit := Height - DIP(10);
  SlotH := DIP(RowH + RowGap);
  if RowLimit > RowTop then
    VisibleRows := (RowLimit - RowTop + DIP(RowGap)) div SlotH
  else
    VisibleRows := 0;
  if VisibleRows < 1 then VisibleRows := 1;
  FMaxScrollRow := N - VisibleRows;
  if FMaxScrollRow < 0 then FMaxScrollRow := 0;
  if FScrollRow > FMaxScrollRow then FScrollRow := FMaxScrollRow;
  if FScrollRow < 0 then FScrollRow := 0;

  if not FLoaded then
  begin
    RowY := RowTop + (RowLimit - RowTop) div 2 - DIP(50);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillCircle(G, Width div 2, RowY + DIP(30), DIP(32), COL_SURFACE);
      GfxEnd(G);
    end;
    DrawIconAt(Canvas, Width div 2 - DIP(18), RowY + DIP(12), DIP(36), DIP(36), GLYPH_LIST, 17, COL_ACCENT_TEXT);
    if not FCore.Running then
    begin
      DrawTextAt(Canvas, 0, RowY + DIP(72), Width, DIP(26), '核心未运行', 12, True, COL_TEXT, taCenter);
      DrawTextAt(Canvas, 0, RowY + DIP(100), Width, DIP(22), '启动核心后即可查看分流规则与命中统计', 9, False, COL_SUBTEXT, taCenter);
    end
    else
    begin
      DrawTextAt(Canvas, 0, RowY + DIP(72), Width, DIP(26), '规则加载失败', 12, True, COL_TEXT, taCenter);
      if FError <> '' then
        DrawTextAt(Canvas, M, RowY + DIP(100), W, DIP(22), FError, 9, False, COL_RED, taCenter);
    end;
  end
  else if N = 0 then
  begin
    RowY := RowTop + (RowLimit - RowTop) div 2 - DIP(40);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillCircle(G, Width div 2, RowY + DIP(28), DIP(30), COL_SURFACE);
      GfxEnd(G);
    end;
    DrawIconAt(Canvas, Width div 2 - DIP(17), RowY + DIP(11), DIP(34), DIP(34), GLYPH_SEARCH, 15, COL_ACCENT_TEXT);
    if FSearchText <> '' then
      DrawTextAt(Canvas, 0, RowY + DIP(68), Width, DIP(26), '没有匹配的规则', 12, True, COL_TEXT, taCenter)
    else
      DrawTextAt(Canvas, 0, RowY + DIP(68), Width, DIP(26), '当前配置暂无规则', 12, True, COL_TEXT, taCenter);
    DrawTextAt(Canvas, 0, RowY + DIP(96), Width, DIP(22), '尝试更换搜索关键字', 9, False, COL_SUBTEXT, taCenter);
  end
  else
  begin
    Count := 0;
    for I := FScrollRow to N - 1 do
    begin
      if Count >= VisibleRows then Break;
      Idx := FFiltered[I];
      RInfo := FRules[Idx];
      RowY := RowTop + Count * SlotH;
      Inc(Count);

      RowR.Left := TblX;
      RowR.Top := RowY;
      RowR.Right := TblX + TblW;
      RowR.Bottom := RowY + DIP(RowH);
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        if (Count and 1) = 0 then Bg := COL_SURFACE else Bg := TColor($00231C16); // subtle alternation
        FillRoundRect(G, RowR.Left, RowR.Top, RowR.Right - RowR.Left, RowR.Bottom - RowR.Top, DIP(9), Bg);
        GfxEnd(G);
      end;

      // index
      DrawTextAt(Canvas, ColIdxX, RowY, ColIdxW, DIP(RowH), IntToStr(RInfo.Index + 1), 8, False, COL_MUTED);

      // type pill
      TypeTxt := RuleTypeLabel(RInfo.RuleType);
      SetCanvasFont(Canvas, 8, True, COL_TEXT);
      TypeW := Canvas.TextWidth(TypeTxt) + DIP(18);
      if TypeW < DIP(46) then TypeW := DIP(46);
      if TypeW > ColTypeW then TypeW := ColTypeW;
      case LowerCase(RInfo.RuleType) of
        'match': begin Accent := COL_AMBER; Soft := COL_AMBER_SOFT; end;
        'geoip', 'geosite': begin Accent := COL_PURPLE; Soft := COL_PURPLE_SOFT; end;
        'ruleset', 'subrule', 'logic': begin Accent := COL_TEAL; Soft := COL_GREEN_SOFT; end;
        'domain', 'domainsuffix', 'domainkeyword', 'domainregex', 'domainwildcard':
          begin Accent := COL_ACCENT_TEXT; Soft := COL_ACCENT_SOFT; end;
      else
        begin Accent := COL_SUBTEXT; Soft := COL_SURFACE2; end;
      end;
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillRoundRect(G, ColTypeX, RowY + (DIP(RowH) - DIP(22)) div 2, TypeW, DIP(22), DIP(11), Soft);
        GfxEnd(G);
      end;
      DrawTextAt(Canvas, ColTypeX, RowY + (DIP(RowH) - DIP(22)) div 2, TypeW, DIP(22), TypeTxt, 8, True, Accent, taCenter);

      // payload
      PayloadTxt := RInfo.Payload;
      if PayloadTxt = '' then PayloadTxt := '—';
      DrawTextAt(Canvas, ColPayloadX, RowY, ColPayloadW, DIP(RowH), PayloadTxt, 9, False, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);

      // policy with colored dot
      Fg := PolicyColor(RInfo.Proxy);
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillCircle(G, ColProxyX + DIP(4), RowY + DIP(RowH) div 2, DIP(3), Fg);
        GfxEnd(G);
      end;
      DrawTextAt(Canvas, ColProxyX + DIP(14), RowY, ColProxyW - DIP(16), DIP(RowH), CleanDisplayName(RInfo.Proxy), 9, True, Fg, taLeftJustify, UiFontName, tlCenter, True);

      // hit count
      if RInfo.HitCount > 0 then Fg := COL_TEXT else Fg := COL_MUTED;
      DrawTextAt(Canvas, ColHitX, RowY, ColHitW, DIP(RowH), FormatCount(RInfo.HitCount), 9, RInfo.HitCount > 0, Fg, taRightJustify);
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
  RR.Left := 0;
  RR.Top := 0;
  RR.Right := 0;
  RR.Bottom := 0;
  PW := 0;
  R := RR;
end;

end.
