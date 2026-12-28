unit uprofileview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, StdCtrls, Types, Math, Windows, LazUTF8, DateUtils,
  uutil, ugfx, umodel, ucore, ubaseview;

type
  TProfileActionEvent = procedure(Action: Integer; const ProfileId: string) of object;
  TProfileAutoUpdateEvent = procedure(AutoOn: Boolean; AMinutes: Integer) of object;

  TProfileView = class(TBaseView)
  private
    FCore: TCoreManager;
    FScroll: Integer;
    FScrollMax: Integer;
    FContentH: Integer;
    FProxyCnt: array of Integer;
    FGroupCnt: array of Integer;
    FRuleCnt: array of Integer;
    FMinutesEdit: TEdit;
    FOnAction: TProfileActionEvent;
    FOnAutoUpdate: TProfileAutoUpdateEvent;
    procedure FillMeta;
    procedure SyncAutoControls;
    procedure MinutesEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure MinutesEditKeyPress(Sender: TObject; var Key: Char);
    procedure MinutesEditChange(Sender: TObject);
    procedure MinutesEditExit(Sender: TObject);
    procedure CommitMinutes;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure Click; override;
    procedure DoRegionClick(Index: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AttachCore(ACore: TCoreManager);
    procedure Reload;
    procedure RefreshAutoUpdate;
    property OnAction: TProfileActionEvent read FOnAction write FOnAction;
    property OnAutoUpdate: TProfileAutoUpdateEvent read FOnAutoUpdate write FOnAutoUpdate;
  end;

implementation

const
  PaletteCount = 5;
  PaletteC1: array[0..PaletteCount - 1] of TColor =
    (TColor($00FF8C3F), TColor($00B3D539), TColor($00FA8BA7), TColor($00FFB648), TColor($00F77E7A));
  PaletteC2: array[0..PaletteCount - 1] of TColor =
    (TColor($00FA8BA7), TColor($0050B5FF), TColor($00FF8C3F), TColor($00F77E7A), TColor($00B3D539));

constructor TProfileView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FScroll := 0;
  FScrollMax := 0;
  FContentH := 0;
  FMinutesEdit := TEdit.Create(Self);
  FMinutesEdit.Parent := Self;
  FMinutesEdit.Alignment := taCenter;
  FMinutesEdit.AutoSize := False;
  FMinutesEdit.BorderStyle := bsNone;
  FMinutesEdit.Color := COL_INPUT;
  FMinutesEdit.Font.Name := UiFontName;
  FMinutesEdit.Font.Size := 10;
  FMinutesEdit.Font.Color := COL_TEXT;
  FMinutesEdit.MaxLength := 5;
  FMinutesEdit.Text := IntToStr(AUTO_UPDATE_DEFAULT_MINUTES);
  FMinutesEdit.OnKeyDown := @MinutesEditKeyDown;
  FMinutesEdit.OnKeyPress := @MinutesEditKeyPress;
  FMinutesEdit.OnChange := @MinutesEditChange;
  FMinutesEdit.OnExit := @MinutesEditExit;
  Resize;
end;

procedure TProfileView.AttachCore(ACore: TCoreManager);
begin
  FCore := ACore;
  Reload;
end;

procedure TProfileView.RefreshAutoUpdate;
begin
  SyncAutoControls;
end;

procedure TProfileView.SyncAutoControls;
var
  Min: Integer;
  Txt: string;
begin
  if FCore = nil then Exit;
  Min := FCore.Settings.AutoUpdateMinutes;
  if (Min < AUTO_UPDATE_MIN_MINUTES) or (Min > AUTO_UPDATE_MAX_MINUTES) then
    Min := AUTO_UPDATE_DEFAULT_MINUTES;
  Txt := IntToStr(Min);
  if FMinutesEdit.Text <> Txt then
    FMinutesEdit.Text := Txt;
  // 开启自动更新后锁定间隔输入框，只读展示当前间隔；关闭时可编辑
  if FMinutesEdit.ReadOnly <> FCore.Settings.AutoUpdateSub then
    FMinutesEdit.ReadOnly := FCore.Settings.AutoUpdateSub;
  if FCore.Settings.AutoUpdateSub then
    FMinutesEdit.Font.Color := COL_MUTED
  else
    FMinutesEdit.Font.Color := COL_TEXT;
  Invalidate;
end;

procedure TProfileView.CommitMinutes;
var
  V, Cur: Integer;
begin
  if FCore = nil then Exit;
  if FMinutesEdit.ReadOnly then
  begin
    SyncAutoControls;
    Exit;
  end;
  V := StrToIntDef(Trim(FMinutesEdit.Text), -1);
  Cur := FCore.Settings.AutoUpdateMinutes;
  if V = Cur then
  begin
    SyncAutoControls;
    Exit;
  end;
  if Assigned(FOnAutoUpdate) then
    FOnAutoUpdate(FCore.Settings.AutoUpdateSub, V);
  SyncAutoControls;
end;

procedure TProfileView.MinutesEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    Key := 0;
    CommitMinutes;
  end
  else if Key = VK_ESCAPE then
  begin
    Key := 0;
    SyncAutoControls;
  end;
end;

procedure TProfileView.MinutesEditKeyPress(Sender: TObject; var Key: Char);
begin
  // 只允许数字：拦截字母、符号、中文等字符；< #32 的控制字符（退格、Ctrl+C/V/A/X 等）放行
  if (Key in ['0'..'9']) or (Key < #32) then Exit;
  Key := #0;
end;

procedure TProfileView.MinutesEditChange(Sender: TObject);
var
  S, T: string;
  I: Integer;
begin
  // 兜底：粘贴、输入法或程序写入时，剔除所有非数字字符
  S := FMinutesEdit.Text;
  T := '';
  for I := 1 to Length(S) do
    if S[I] in ['0'..'9'] then
      T := T + S[I];
  if T <> S then
    FMinutesEdit.Text := T;
end;

procedure TProfileView.MinutesEditExit(Sender: TObject);
begin
  CommitMinutes;
end;

procedure TProfileView.Resize;
begin
  inherited Resize;
  Invalidate;
end;

procedure TProfileView.FillMeta;
var
  I, P, G, R: Integer;
  Pr: TProfile;
  Yaml: string;
begin
  if FCore = nil then Exit;
  SetLength(FProxyCnt, FCore.Profiles.Count);
  SetLength(FGroupCnt, FCore.Profiles.Count);
  SetLength(FRuleCnt, FCore.Profiles.Count);
  for I := 0 to FCore.Profiles.Count - 1 do
  begin
    Pr := FCore.Profiles.Item(I);
    P := 0;
    G := 0;
    R := 0;
    if FCore.Profiles.GetYaml(Pr.Id, Yaml) then
      AnalyzeYaml(Yaml, P, G, R);
    FProxyCnt[I] := P;
    FGroupCnt[I] := G;
    FRuleCnt[I] := R;
  end;
end;

procedure TProfileView.Reload;
begin
  FillMeta;
  SyncAutoControls;
end;

procedure TProfileView.Click;
begin
  // 点击页面空白 / 按钮 / 开关前，先提交输入框里尚未回车或失焦的分钟数，
  // 避免切换开关时按旧值保存、或输入被随后的界面刷新覆盖。
  CommitMinutes;
  inherited Click;
end;

procedure TProfileView.DoRegionClick(Index: Integer);
var
  R: TViewRegion;
  V: Integer;
begin
  if (Index < 0) or (FCore = nil) then Exit;
  if Index > High(FRegions) then Exit;
  R := FRegions[Index];
  if R.Action = 20 then
  begin
    V := StrToIntDef(Trim(FMinutesEdit.Text), FCore.Settings.AutoUpdateMinutes);
    if (V < AUTO_UPDATE_MIN_MINUTES) or (V > AUTO_UPDATE_MAX_MINUTES) then
      V := FCore.Settings.AutoUpdateMinutes;
    if Assigned(FOnAutoUpdate) then
      FOnAutoUpdate(not FCore.Settings.AutoUpdateSub, V);
    SyncAutoControls;
    Exit;
  end;
  if Assigned(FOnAction) then
    FOnAction(R.Action, R.Param);
end;

function TProfileView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  Step: Integer;
begin
  Result := False;
  if FScrollMax <= 0 then Exit;
  Step := (WheelDelta div 120) * DIP(74);
  if Step = 0 then
  begin
    if WheelDelta > 0 then Step := DIP(40) else Step := -DIP(40);
  end;
  FScroll := ClampInt(FScroll - Step, 0, FScrollMax);
  FHoverRegion := -1;
  Invalidate;
  Result := True;
end;

procedure TProfileView.Paint;
const
  CardH = 132;
  CardGap = 14;
var
  G: TGpGraphics;
  M, W, ToolbarH, ScrollTop, ViewBottom, ViewH: Integer;
  Y, CardX, CardW, Idx, I, HashIdx: Integer;
  R, BtnR, ClientR: TRect;
  ActiveId, ActiveName, Summary, SrcText, MetaText, TrafficTxt: string;
  Pr: TProfile;
  ButtonsW, AvX, AvY, AvS, TextX, TextW, BtnX, BtnY, BtnH, BtnW: Integer;
  IsActive, IsHover: Boolean;
  Bg, Fg, TrafficColor: TColor;
  Total: Integer;
  BarX, BarTop, BarW, BarH: Integer;
  SwX, SwY, SwW, SwH: Integer;
  EdX, EdY, EdW, EdH, Lx, TitleW, HintX, HintW: Integer;
  AutoOn: Boolean;
  AutoMin: Integer;
  HintText: string;

  function ButtonWidth(const ACap: string): Integer;
  begin
    SetCanvasFont(Canvas, 9, True, COL_TEXT);
    Result := Canvas.TextWidth(ACap) + DIP(44);
    if Result < DIP(64) then Result := DIP(64);
    if Result > DIP(104) then Result := DIP(104);
  end;

  function TrafficLine(const P: TProfile): string;
  var
    Used, Remaining: Int64;
    S: string;
  begin
    Result := '';
    if not P.TrafficValid then Exit;
    Used := P.TrafficUpload + P.TrafficDownload;
    if P.TrafficTotal > 0 then
    begin
      Remaining := P.TrafficTotal - Used;
      if Remaining < 0 then Remaining := 0;
      S := Format('已用 %s / %s  ·  剩余 %s',
        [FormatBytes(Used), FormatBytes(P.TrafficTotal), FormatBytes(Remaining)]);
    end
    else
      S := Format('已用 %s（上传 %s / 下载 %s）',
        [FormatBytes(Used), FormatBytes(P.TrafficUpload), FormatBytes(P.TrafficDownload)]);
    if P.TrafficExpire > 0 then
    begin
      S := S + '  ·  到期 ' + FormatDateTime('yyyy-mm-dd', UnixToDateTime(P.TrafficExpire, False));
      if UnixToDateTime(P.TrafficExpire, False) < Now then
        S := S + '（已过期）';
    end;
    Result := '订阅流量  ' + S;
  end;

  procedure DrawActionButton(const AR: TRect; const ACap, AGlyph: string; AAccent, ASoft: TColor;
    AHovered, ADisabled, ADangerHover: Boolean);
  var
    GG: TGpGraphics;
    BgB, FgB: TColor;
    GW, TW, TX, TY, TH, TotalW: Integer;
  begin
    if ADisabled then
    begin
      BgB := ASoft;
      FgB := AAccent;
    end
    else if AHovered then
    begin
      BgB := AAccent;
      if ADangerHover then FgB := COL_WHITE else FgB := COL_BG_DEEP;
    end
    else
    begin
      BgB := ASoft;
      FgB := AAccent;
    end;
    GG := GfxBegin(Canvas);
    if GG <> nil then
    begin
      FillRoundRect(GG, AR.Left, AR.Top, AR.Right - AR.Left, AR.Bottom - AR.Top, DIP(9), BgB);
      if (not AHovered) and (not ADisabled) then
        DrawRoundRect(GG, AR.Left, AR.Top, AR.Right - AR.Left - 1, AR.Bottom - AR.Top - 1, DIP(9), 1, AAccent, 65);
      GfxEnd(GG);
    end;
    SetIconFont(Canvas, 8, FgB);
    GW := Canvas.TextWidth(AGlyph);
    SetCanvasFont(Canvas, 9, True, FgB);
    TW := Canvas.TextWidth(ACap);
    TotalW := GW + DIP(5) + TW;
    TX := AR.Left + ((AR.Right - AR.Left) - TotalW) div 2;
    TY := AR.Top;
    TH := AR.Bottom - AR.Top;
    DrawIconAt(Canvas, TX, TY, GW + DIP(3), TH, AGlyph, 8, FgB, taLeftJustify);
    DrawTextEx(Canvas, TX + GW + DIP(5), TY, TW + DIP(3), TH, ACap, taLeftJustify, tlCenter, False);
  end;

  procedure AddButton(const ACap, AGlyph: string; AAction: Integer; AAccent, ASoft: TColor;
    ADisabled, ADangerHover: Boolean; const AId: string);
  var
    BW, BI: Integer;
    BR: TRect;
  begin
    BW := ButtonWidth(ACap);
    BR.Left := BtnX - BW;
    BR.Top := BtnY;
    BR.Right := BtnX;
    BR.Bottom := BtnY + BtnH;
    Dec(BtnX, BW + DIP(8));
    if ADisabled then
      BI := -1
    else
    begin
      BI := Length(FRegions);
      AddRegion(BR.Left, BR.Top, BR.Right, BR.Bottom, AAction, 0, 0, AId);
    end;
    DrawActionButton(BR, ACap, AGlyph, AAccent, ASoft, (BI >= 0) and (FHoverRegion = BI), ADisabled, ADangerHover);
  end;

begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  ClearRegions;
  if FCore = nil then Exit;

  M := DIP(28);
  W := Width - 2 * M;
  if W < DIP(300) then Exit;
  ToolbarH := DIP(44);
  BarX := M;
  BarW := W - DIP(10);
  BarTop := ToolbarH + DIP(8);
  BarH := DIP(50);
  ScrollTop := BarTop + BarH + DIP(12);
  ViewBottom := Height - DIP(10);
  ViewH := ViewBottom - ScrollTop;
  if ViewH < DIP(80) then ViewH := DIP(80);

  Total := FCore.Profiles.Count;
  if Length(FProxyCnt) <> Total then FillMeta;

  ActiveId := FCore.Settings.ActiveProfileId;
  ActiveName := '';
  if FCore.Profiles.ActiveProfile(ActiveId, Pr) then
  begin
    ActiveId := Pr.Id;
    ActiveName := CleanDisplayName(Pr.Name);
  end;

  if Total = 0 then
  begin
    Y := ScrollTop + (ViewH div 2) - DIP(64);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillCircle(G, Width div 2, Y + DIP(34), DIP(34), COL_SURFACE);
      GfxEnd(G);
    end;
    DrawIconAt(Canvas, Width div 2 - DIP(20), Y + DIP(14), DIP(40), DIP(40), GLYPH_DOC, 20, COL_ACCENT_TEXT);
    DrawTextAt(Canvas, 0, Y + DIP(80), Width, DIP(28), '还没有配置文件', 13, True, COL_TEXT, taCenter);
    DrawTextAt(Canvas, 0, Y + DIP(110), Width, DIP(24), '点击右上角「新建配置」或导入订阅开始使用', 9, False, COL_SUBTEXT, taCenter);
  end
  else
  begin
    Y := ScrollTop - FScroll;
    CardX := M;
    CardW := W - DIP(10);
    BtnH := DIP(34);

    for I := 0 to Total - 1 do
    begin
      if (Y + DIP(CardH) >= ScrollTop - DIP(4)) and (Y <= ViewBottom + DIP(4)) then
      begin
        Pr := FCore.Profiles.Item(I);
        IsActive := Pr.Id = ActiveId;

        G := GfxBegin(Canvas);
        if G <> nil then
        begin
          FillRoundRect(G, CardX, Y, CardW, DIP(CardH), DIP(16), COL_SURFACE);
          if IsActive then
            DrawRoundRect(G, CardX, Y, CardW - 1, DIP(CardH) - 1, DIP(16), 1, COL_ACCENT, 150)
          else
            DrawRoundRect(G, CardX, Y, CardW - 1, DIP(CardH) - 1, DIP(16), 1, COL_BORDER_SOFT);
          GfxEnd(G);
        end;

        // avatar
        AvS := DIP(64);
        AvX := CardX + DIP(22);
        AvY := Y + (DIP(CardH) - AvS) div 2;
        HashIdx := 0;
        for Idx := 1 to Length(Pr.Id) do
          HashIdx := (HashIdx * 31 + Ord(Pr.Id[Idx])) mod PaletteCount;
        G := GfxBegin(Canvas);
        if G <> nil then
        begin
          FillRoundRectGradient(G, AvX, AvY, AvS, AvS, DIP(15), PaletteC1[HashIdx], PaletteC2[HashIdx], 255, 255, True);
          GfxEnd(G);
        end;
        DrawIconAt(Canvas, AvX, AvY, AvS, AvS, GLYPH_DOC, 21, COL_WHITE);

        // buttons zone from right
        BtnY := Y + (DIP(CardH) - BtnH) div 2;
        // compute buttons total width for text clipping
        ButtonsW := 0;
        if IsActive then Inc(ButtonsW, ButtonWidth('使用中') + DIP(8))
        else Inc(ButtonsW, ButtonWidth('启用') + DIP(8));
        Inc(ButtonsW, ButtonWidth('编辑') + DIP(8));
        if Pr.Url <> '' then Inc(ButtonsW, ButtonWidth('更新') + DIP(8));
        Inc(ButtonsW, ButtonWidth('删除') + DIP(8));

        BtnX := CardX + CardW - DIP(20);
        AddButton('删除', GLYPH_DELETE, 13, COL_RED, COL_RED_SOFT, False, True, Pr.Id);
        if Pr.Url <> '' then
          AddButton('更新', GLYPH_REFRESH, 12, COL_SUBTEXT, COL_SURFACE2, False, False, Pr.Id);
        AddButton('编辑', GLYPH_EDIT, 11, COL_SUBTEXT, COL_SURFACE2, False, False, Pr.Id);
        if IsActive then
          AddButton('使用中', GLYPH_CHECK, 10, COL_GREEN, COL_GREEN_SOFT, True, False, Pr.Id)
        else
          AddButton('启用', GLYPH_PLAY, 10, COL_ACCENT_TEXT, COL_ACCENT_SOFT, False, False, Pr.Id);

        TextX := AvX + AvS + DIP(18);
        TextW := (BtnX - DIP(12)) - TextX;
        if TextW < DIP(100) then TextW := DIP(100);

        DrawTextAt(Canvas, TextX, Y + DIP(14), TextW, DIP(28), CleanDisplayName(Pr.Name), 13, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
        if Pr.UpdatedAt <> '' then
          SrcText := '最后更新  ' + Pr.UpdatedAt
        else
          SrcText := '';
        DrawTextAt(Canvas, TextX, Y + DIP(42), TextW, DIP(20), SrcText, 9, False, COL_MUTED);

        // bottom line: active badge + counts
        Idx := 0;
        BtnR.Left := TextX;
        BtnR.Top := Y + DIP(68);
        BtnR.Right := TextX + DIP(66);
        BtnR.Bottom := BtnR.Top + DIP(24);
        if IsActive then
        begin
          G := GfxBegin(Canvas);
          if G <> nil then
          begin
            FillRoundRect(G, BtnR.Left, BtnR.Top, BtnR.Right - BtnR.Left, BtnR.Bottom - BtnR.Top, DIP(12), COL_GREEN_SOFT);
            GfxEnd(G);
          end;
          DrawTextAt(Canvas, BtnR.Left, BtnR.Top, BtnR.Right - BtnR.Left, BtnR.Bottom - BtnR.Top, '使用中', 8, True, COL_GREEN, taCenter);
          Idx := DIP(76);
        end;
        MetaText := Format('%d 个代理 · %d 个分组 · %d 条规则', [FProxyCnt[I], FGroupCnt[I], FRuleCnt[I]]);
        DrawTextAt(Canvas, TextX + Idx, Y + DIP(68), TextW - Idx, DIP(24), MetaText, 9, False, COL_SUBTEXT);

        // subscription traffic info (parsed from Subscription-Userinfo response header)
        TrafficTxt := TrafficLine(Pr);
        if TrafficTxt <> '' then
        begin
          TrafficColor := COL_TEAL;
          if Pr.TrafficExpire > 0 then
          begin
            if UnixToDateTime(Pr.TrafficExpire, False) < Now then
              TrafficColor := COL_RED;
          end;
          if (TrafficColor = COL_TEAL) and (Pr.TrafficTotal > 0) and
            (Pr.TrafficUpload + Pr.TrafficDownload >= Pr.TrafficTotal) then
            TrafficColor := COL_RED
          else if (TrafficColor = COL_TEAL) and (Pr.TrafficTotal > 0) and
            ((Pr.TrafficUpload + Pr.TrafficDownload) * 4 >= Pr.TrafficTotal * 3) then
            TrafficColor := COL_AMBER;
          DrawTextAt(Canvas, TextX, Y + DIP(96), TextW, DIP(20), TrafficTxt, 9, False,
            TrafficColor, taLeftJustify, UiFontName, tlCenter, True);
        end;
      end;
      Inc(Y, DIP(CardH) + DIP(CardGap));
    end;

    FContentH := (Y - (ScrollTop - FScroll)) + DIP(6);
    FScrollMax := FContentH - ViewH;
    if FScrollMax < 0 then FScrollMax := 0;
    if FScroll > FScrollMax then
    begin
      FScroll := FScrollMax;
      Invalidate;
    end;
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      DrawScrollbar(G, Width - DIP(11), ScrollTop, ViewH, FContentH, ViewH, FScroll);
      GfxEnd(G);
    end;
  end;

  // ---- fixed toolbar overlay ----
  Canvas.Brush.Color := COL_BG;
  ClientR.Left := M - DIP(4);
  ClientR.Top := 0;
  ClientR.Right := Width;
  ClientR.Bottom := ScrollTop - DIP(4);
  Canvas.FillRect(ClientR);

  Summary := Format('共 %d 个配置  ·  当前：', [Total]) + ActiveName;
  DrawTextAt(Canvas, M, DIP(6), W - DIP(400), ToolbarH - DIP(6), Summary, 10, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);

  // toolbar buttons from right to left: 新建配置, 从 URL 导入, 导入文件
  BtnH := DIP(36);
  BtnY := DIP(5);
  BtnX := M + W;

  // 新建配置
  BtnW := DIP(108);
  R.Left := BtnX - BtnW;
  R.Top := BtnY;
  R.Right := BtnX;
  R.Bottom := BtnY + BtnH;
  BtnX := R.Left - DIP(10);
  Idx := Length(FRegions);
  AddRegion(R.Left, R.Top, R.Right, R.Bottom, 3, 0, 0);
  IsHover := FHoverRegion = Idx;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if IsHover then Bg := COL_ACCENT_HOVER else Bg := COL_ACCENT;
    FillRoundRect(G, R.Left, R.Top, BtnW, BtnH, DIP(10), Bg);
    GfxEnd(G);
  end;
  DrawActionButton(R, '新建配置', GLYPH_ADD, COL_ACCENT_TEXT, COL_ACCENT_SOFT, IsHover, False, False);
  // Redraw primary button text in white by overpainting text manually (button helper uses accent-soft colors)
  // Simpler: clear the button and draw white caption.
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if IsHover then Bg := COL_ACCENT_HOVER else Bg := COL_ACCENT;
    FillRoundRect(G, R.Left, R.Top, BtnW, BtnH, DIP(10), Bg);
    GfxEnd(G);
  end;
  SetIconFont(Canvas, 8, COL_WHITE);
  I := Canvas.TextWidth(GLYPH_ADD);
  SetCanvasFont(Canvas, 9, True, COL_WHITE);
  HashIdx := Canvas.TextWidth('新建配置');
  Y := R.Left + (BtnW - (I + DIP(5) + HashIdx)) div 2;
  DrawIconAt(Canvas, Y, R.Top, I + DIP(3), BtnH, GLYPH_ADD, 8, COL_WHITE, taLeftJustify);
  DrawTextEx(Canvas, Y + I + DIP(5), R.Top, HashIdx + DIP(3), BtnH, '新建配置', taLeftJustify, tlCenter, False);

  // 从 URL 导入
  BtnW := DIP(132);
  R.Left := BtnX - BtnW;
  R.Right := BtnX;
  BtnX := R.Left - DIP(10);
  Idx := Length(FRegions);
  AddRegion(R.Left, R.Top, R.Right, R.Bottom, 2, 0, 0);
  IsHover := FHoverRegion = Idx;
  if IsHover then
  begin
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillRoundRect(G, R.Left, R.Top, BtnW, BtnH, DIP(10), COL_ACCENT);
      GfxEnd(G);
    end;
    DrawActionButton(R, '从 URL 导入', GLYPH_DOWNLOAD, COL_WHITE, COL_WHITE, False, False, False);
    // paint caption/icon in dark text over accent
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillRoundRect(G, R.Left, R.Top, BtnW, BtnH, DIP(10), COL_ACCENT);
      GfxEnd(G);
    end;
    SetIconFont(Canvas, 8, COL_WHITE);
    I := Canvas.TextWidth(GLYPH_DOWNLOAD);
    SetCanvasFont(Canvas, 9, True, COL_WHITE);
    HashIdx := Canvas.TextWidth('从 URL 导入');
    Y := R.Left + (BtnW - (I + DIP(5) + HashIdx)) div 2;
    DrawIconAt(Canvas, Y, R.Top, I + DIP(3), BtnH, GLYPH_DOWNLOAD, 8, COL_WHITE, taLeftJustify);
    DrawTextEx(Canvas, Y + I + DIP(5), R.Top, HashIdx + DIP(3), BtnH, '从 URL 导入', taLeftJustify, tlCenter, False);
  end
  else
    DrawActionButton(R, '从 URL 导入', GLYPH_DOWNLOAD, COL_SUBTEXT, COL_SURFACE2, False, False, False);

  // 导入文件
  BtnW := DIP(116);
  R.Left := BtnX - BtnW;
  R.Right := BtnX;
  Idx := Length(FRegions);
  AddRegion(R.Left, R.Top, R.Right, R.Bottom, 1, 0, 0);
  IsHover := FHoverRegion = Idx;
  DrawActionButton(R, '导入文件', GLYPH_IMPORT, COL_SUBTEXT, COL_SURFACE2, IsHover, False, False);

  // ---- 自动更新订阅 bar ----
  AutoOn := FCore.Settings.AutoUpdateSub;
  AutoMin := FCore.Settings.AutoUpdateMinutes;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, BarX, BarTop, BarW, BarH, DIP(12), COL_SURFACE);
    DrawRoundRect(G, BarX, BarTop, BarW - 1, BarH - 1, DIP(12), 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;

  DrawIconAt(Canvas, BarX + DIP(14), BarTop, DIP(24), BarH, GLYPH_SYNC, 9, COL_ACCENT_TEXT);

  // 标题放进固定宽度槽位并允许省略号裁剪：在部分 DPI / 字体回退组合下粗体文本的实际渲染
  // 宽度会大于 Canvas.TextWidth 的测量值，按测量值紧贴摆放会被右侧开关遮挡。
  SetCanvasFont(Canvas, 10, True, COL_TEXT);
  TitleW := Max(Canvas.TextWidth('自动更新订阅') + DIP(24), DIP(102));
  DrawTextAt(Canvas, BarX + DIP(40), BarTop, TitleW, BarH, '自动更新订阅', 10, True,
    COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);

  // toggle switch
  SwW := DIP(42);
  SwH := DIP(24);
  SwX := BarX + DIP(40) + TitleW;
  SwY := BarTop + (BarH - SwH) div 2;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if AutoOn then
    begin
      FillRoundRect(G, SwX, SwY, SwW, SwH, SwH div 2, COL_ACCENT);
      FillCircle(G, SwX + SwW - SwH div 2, SwY + SwH div 2, SwH div 2 - DIP(3), COL_WHITE);
    end
    else
    begin
      FillRoundRect(G, SwX, SwY, SwW, SwH, SwH div 2, COL_SURFACE2);
      DrawRoundRect(G, SwX, SwY, SwW - 1, SwH - 1, SwH div 2, 1, COL_BORDER);
      FillCircle(G, SwX + SwH div 2, SwY + SwH div 2, SwH div 2 - DIP(3), COL_MUTED);
    end;
    GfxEnd(G);
  end;
  AddRegion(SwX - DIP(6), SwY - DIP(6), SwX + SwW + DIP(6), SwY + SwH + DIP(6), 20, 0, 0);

  // 每 [ 720 ] 分钟
  Lx := SwX + SwW + DIP(18);
  DrawTextAt(Canvas, Lx, BarTop, DIP(20), BarH, '每', 9, False, COL_SUBTEXT,
    taLeftJustify, UiFontName, tlCenter, False);
  EdW := DIP(66);
  EdH := DIP(30);
  EdX := Lx + DIP(22);
  EdY := BarTop + (BarH - EdH) div 2;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, EdX, EdY, EdW, EdH, DIP(8), COL_INPUT);
    DrawRoundRect(G, EdX, EdY, EdW - 1, EdH - 1, DIP(8), 1, COL_BORDER);
    GfxEnd(G);
  end;
  if FMinutesEdit.Parent = Self then
    FMinutesEdit.SetBounds(EdX + DIP(6), EdY + DIP(4), EdW - DIP(12), EdH - DIP(8));
  DrawTextAt(Canvas, EdX + EdW + DIP(8), BarTop, DIP(32), BarH, '分钟', 9, False, COL_SUBTEXT,
    taLeftJustify, UiFontName, tlCenter, False);

  if AutoOn then
    HintText := '每 ' + FormatMinuteSpan(AutoMin) + ' 自动刷新全部远程订阅'
  else
    HintText := '已关闭';
  HintX := EdX + EdW + DIP(48);
  HintW := BarX + BarW - DIP(16) - HintX;
  if HintW > DIP(80) then
    DrawTextAt(Canvas, HintX, BarTop, HintW, BarH, HintText, 9, False,
      COL_MUTED, taRightJustify, UiFontName, tlCenter, True);

  ValidateHover;
end;

end.
