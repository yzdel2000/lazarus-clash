unit udashboardview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx, umodel, ucore, ubaseview;

type
  TDashboardModeEvent = procedure(const Mode: string) of object;

  TDashboardView = class(TBaseView)
  private
    FCore: TCoreManager;
    FConn: TConnSnapshot;
    FUpRate: Double;
    FDownRate: Double;
    FSamplesUp: array[0..59] of Double;
    FSamplesDown: array[0..59] of Double;
    FSampleCount: Integer;
    FHeroIcon: HICON;
    FOnCoreToggle: TNotifyEvent;
    FOnModeChange: TDashboardModeEvent;
    FOnOpenProfiles: TNotifyEvent;
    procedure DrawChart(G: TGpGraphics; X, Y, W, H: Integer; const ClipRect: TRect);
    procedure DrawInfo(G: TGpGraphics; X, Y, W, H: Integer);
  protected
    procedure Paint; override;
    procedure DoRegionClick(Index: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AttachCore(ACore: TCoreManager);
    procedure SetLive(const AConn: TConnSnapshot; AUpRate, ADownRate: Double);
    procedure ResetLive;
    procedure PushSample(AUp, ADown: Double);
    property OnCoreToggle: TNotifyEvent read FOnCoreToggle write FOnCoreToggle;
    property OnModeChange: TDashboardModeEvent read FOnModeChange write FOnModeChange;
    property OnOpenProfiles: TNotifyEvent read FOnOpenProfiles write FOnOpenProfiles;
  end;

implementation

const
  ModeSegNames: array[0..2] of string = ('规则', '全局', '直连');

constructor TDashboardView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FillChar(FConn, SizeOf(FConn), 0);
  FSampleCount := 0;
  FUpRate := 0;
  FDownRate := 0;
  FHeroIcon := LoadAppIconHandle(DIP(64));
end;

destructor TDashboardView.Destroy;
begin
  if FHeroIcon <> 0 then
    DestroyIcon(FHeroIcon);
  inherited Destroy;
end;

procedure TDashboardView.AttachCore(ACore: TCoreManager);
begin
  FCore := ACore;
  Invalidate;
end;

procedure TDashboardView.SetLive(const AConn: TConnSnapshot; AUpRate, ADownRate: Double);
begin
  FConn := AConn;
  FUpRate := AUpRate;
  FDownRate := ADownRate;
  Invalidate;
end;

procedure TDashboardView.ResetLive;
begin
  FillChar(FConn, SizeOf(FConn), 0);
  FConn.Memory := 0;
  FUpRate := 0;
  FDownRate := 0;
  Invalidate;
end;

procedure TDashboardView.PushSample(AUp, ADown: Double);
var
  I: Integer;
begin
  if FSampleCount < 60 then
    Inc(FSampleCount)
  else
  begin
    for I := 0 to 58 do
    begin
      FSamplesUp[I] := FSamplesUp[I + 1];
      FSamplesDown[I] := FSamplesDown[I + 1];
    end;
  end;
  FSamplesUp[FSampleCount - 1] := AUp;
  FSamplesDown[FSampleCount - 1] := ADown;
end;

procedure TDashboardView.DrawChart(G: TGpGraphics; X, Y, W, H: Integer; const ClipRect: TRect);
begin
  // Implemented in Paint below through helper local functions; this stub is unused.
end;

procedure TDashboardView.DrawInfo(G: TGpGraphics; X, Y, W, H: Integer);
begin
end;

procedure TDashboardView.DoRegionClick(Index: Integer);
var
  R: TViewRegion;
begin
  R := FRegions[Index];
  case R.Action of
    1: if Assigned(FOnCoreToggle) then FOnCoreToggle(Self);
    2: if Assigned(FOnModeChange) then FOnModeChange('rule');
    3: if Assigned(FOnModeChange) then FOnModeChange('global');
    4: if Assigned(FOnModeChange) then FOnModeChange('direct');
    5: if Assigned(FOnOpenProfiles) then FOnOpenProfiles(Self);
  end;
end;

procedure TDashboardView.Paint;
var
  G: TGpGraphics;
  M, TopY, W, HeroH, StatsY, StatsH, StatsBottom, BottomY, BottomH: Integer;
  ChartW, InfoW, Gap, CardW: Integer;
  Run, ProxyOn, AutoProxy: Boolean;
  Mode, ProfileName, Headline, SubTitle, Cur: string;
  P: TProfile;
  VB: TGpRect;
  X, Y, I, Idx: Integer;
  Bg, Fg, Border, Accent: TColor;
  BtnText, BtnGlyph: string;
  BtnR, SegR, SR, Region: TRect;
  ActiveSeg: Integer;

  procedure DrawStatCard(const AX: Integer; const ATitle, AValue, AGlyph: string; AAccent, ASoft: TColor);
  var
    G2: TGpGraphics;
  begin
    G2 := GfxBegin(Canvas);
    if G2 <> nil then
    begin
      FillRoundRect(G2, AX, StatsY, CardW, StatsH, DIP(15), COL_SURFACE);
      DrawRoundRect(G2, AX, StatsY, CardW - 1, StatsH - 1, DIP(15), 1, COL_BORDER_SOFT);
      FillCircle(G2, AX + DIP(36), StatsY + DIP(33), DIP(18), ASoft);
      GfxEnd(G2);
    end;
    DrawIconAt(Canvas, AX + DIP(18), StatsY + DIP(15), DIP(36), DIP(36), AGlyph, 12, AAccent);
    DrawTextAt(Canvas, AX + DIP(63), StatsY + DIP(16), CardW - DIP(78), DIP(34), ATitle, 9, False, COL_SUBTEXT);
    DrawTextAt(Canvas, AX + DIP(18), StatsY + DIP(54), CardW - DIP(36), DIP(38), AValue, 17, True, COL_TEXT);
  end;

  procedure DrawLegend(const AX, AY: Integer; const AText: string; AColor: TColor);
  var
    TW: Integer;
    GL: TGpGraphics;
  begin
    SetCanvasFont(Canvas, 9, False, AColor);
    TW := Canvas.TextWidth(AText);
    GL := GfxBegin(Canvas);
    if GL <> nil then
    begin
      FillCircle(GL, AX, AY, DIP(4), AColor);
      GfxEnd(GL);
    end;
    DrawTextAt(Canvas, AX + DIP(10), AY - DIP(10), TW + DIP(4), DIP(20), AText, 9, False, AColor);
  end;

var
  PlotL, PlotT, PlotR, PlotB, PlotW, PlotH, Samples, I2, PX, PY, PY2: Integer;
  MaxVal: Double;
  PtsDown, PtsUp: array of TPoint;
  V: Double;
  RowY, RowH, InfoY: Integer;
  Rows: array[0..6] of array[0..1] of string;
  LabelW, TW: Integer;
  LinkR: TRect;
  HeroRight: Integer;
  CW, CH: Integer;
  TitleTxt: string;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  ClearRegions;
  if FCore = nil then Exit;

  M := DIP(28);
  TopY := DIP(18);
  W := Width - 2 * M;
  if W < DIP(300) then Exit;

  Run := FCore.Running;
  AutoProxy := FCore.Settings.AutoSystemProxy;
  if Assigned(FCore) then
    ProxyOn := FCore.IsSystemProxyOn and Run
  else
    ProxyOn := False;
  Mode := FCore.Settings.Mode;
  if not ValidMode(Mode) then Mode := 'rule';
  if not FCore.Profiles.ActiveProfile(FCore.Settings.ActiveProfileId, P) then
  begin
    ProfileName := '—';
  end
  else
    ProfileName := CleanDisplayName(P.Name);

  ActiveSeg := 0;
  if Mode = 'global' then ActiveSeg := 1
  else if Mode = 'direct' then ActiveSeg := 2;

  { ---------- Hero card ---------- }
  HeroH := DIP(184);
  VB.X := M;
  VB.Y := TopY;
  VB.Width := W;
  VB.Height := HeroH;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRectGradient(G, M, TopY, W, HeroH, DIP(18), COL_HERO_FROM, COL_HERO_TO, 255, 255, True);
    SetClipRoundRect(G, M, TopY, W, HeroH, DIP(18));
    // decorative shapes on the right
    HeroRight := M + W;
    FillCircle(G, HeroRight - DIP(22), TopY + DIP(8), DIP(128), COL_ACCENT, 24);
    FillCircle(G, HeroRight - DIP(196), TopY + HeroH + DIP(8), DIP(92), COL_PURPLE, 22);
    DrawCircle(G, HeroRight - DIP(102), TopY + DIP(100), DIP(56), COL_ACCENT, 90, 2);
    DrawCircle(G, HeroRight - DIP(102), TopY + DIP(100), DIP(78), COL_ACCENT, 40, 1);
    FillCircle(G, HeroRight - DIP(102), TopY + DIP(100), DIP(37), COL_SURFACE, 120);
    FillCircle(G, HeroRight - DIP(102), TopY + DIP(100), DIP(37), COL_ACCENT, 70);
    FillCircle(G, HeroRight - DIP(160), TopY + DIP(44), DIP(5), COL_TEAL, 220);
    FillCircle(G, HeroRight - DIP(44), TopY + DIP(150), DIP(4), COL_PURPLE, 230);
    FillCircle(G, HeroRight - DIP(166), TopY + DIP(140), DIP(3), COL_WHITE, 130);
    // status pill background
    if Run then
    begin
      FillRoundRect(G, M + DIP(26), TopY + DIP(22), DIP(94), DIP(26), DIP(13), COL_GREEN, 42);
      FillCircle(G, M + DIP(42), TopY + DIP(35), DIP(4), COL_GREEN);
    end
    else
    begin
      FillRoundRect(G, M + DIP(26), TopY + DIP(22), DIP(94), DIP(26), DIP(13), COL_MUTED, 52);
      FillCircle(G, M + DIP(42), TopY + DIP(35), DIP(4), COL_MUTED);
    end;
    ResetClip(G);
    GfxEnd(G);
  end;

  // app icon on the orb
  HeroRight := M + W;
  DrawAppIconHandle(Canvas, HeroRight - DIP(102) - DIP(32), TopY + DIP(100) - DIP(32),
    DIP(64), FHeroIcon);

  if Run then
    DrawTextAt(Canvas, M + DIP(54), TopY + DIP(22), DIP(62), DIP(26), '运行中', 9, True, COL_GREEN)
  else
    DrawTextAt(Canvas, M + DIP(54), TopY + DIP(22), DIP(62), DIP(26), '未启动', 9, True, COL_SUBTEXT);

  if Run then
  begin
    Headline := '网络由 Concord 接管';
    SubTitle := '当前配置「' + ProfileName + '」 · ' + ModeDisplay(Mode) +
      ' · 混合端口 127.0.0.1:' + IntToStr(FCore.Settings.MixedPort);
  end
  else
  begin
    Headline := '核心尚未启动';
    SubTitle := '启动核心后，即可通过代理节点与分流规则访问网络';
  end;

  DrawTextAt(Canvas, M + DIP(26), TopY + DIP(54), W - DIP(250), DIP(38), Headline, 21, True, COL_WHITE);
  DrawTextAt(Canvas, M + DIP(28), TopY + DIP(94), W - DIP(258), DIP(24), SubTitle, 9, False,
    TColor($00D8E2F2));

  // primary button
  BtnR.Left := M + DIP(26);
  BtnR.Top := TopY + DIP(128);
  BtnR.Right := BtnR.Left + DIP(128);
  BtnR.Bottom := BtnR.Top + DIP(38);
  if Run then
  begin
    BtnText := '停止核心';
    BtnGlyph := GLYPH_STOP;
    if IsHoverAction(1) then
    begin
      Bg := COL_RED;
      Fg := COL_WHITE;
    end
    else
    begin
      Bg := COL_SURFACE;
      Bg := TColor($00F4F7FB);
      Fg := COL_BG_DEEP;
    end;
  end
  else
  begin
    BtnText := '启动核心';
    BtnGlyph := GLYPH_PLAY;
    Bg := COL_ACCENT;
    if IsHoverAction(1) then Bg := COL_ACCENT_HOVER;
    Fg := COL_WHITE;
  end;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, BtnR.Left, BtnR.Top, BtnR.Right - BtnR.Left, BtnR.Bottom - BtnR.Top, DIP(10), Bg);
    // mode segmented background
    SR.Left := BtnR.Right + DIP(16);
    SR.Top := BtnR.Top;
    SR.Right := SR.Left + DIP(234);
    SR.Bottom := BtnR.Bottom;
    FillRoundRect(G, SR.Left, SR.Top, SR.Right - SR.Left, SR.Bottom - SR.Top, DIP(10), COL_BG_DEEP, 150);
    for I := 0 to 2 do
    begin
      SegR.Left := SR.Left + I * (DIP(234) div 3);
      SegR.Right := SegR.Left + (DIP(234) div 3);
      SegR.Top := SR.Top + DIP(3);
      SegR.Bottom := SR.Bottom - DIP(3);
      if I = ActiveSeg then
        FillRoundRect(G, SegR.Left, SegR.Top, SegR.Right - SegR.Left, SegR.Bottom - SegR.Top, DIP(8), COL_ACCENT)
      else if IsHoverAction(2 + I) then
        FillRoundRect(G, SegR.Left, SegR.Top, SegR.Right - SegR.Left, SegR.Bottom - SegR.Top, DIP(8), COL_WHITE, 22);
    end;
    GfxEnd(G);
  end;

  SetIconFont(Canvas, 9, Fg);
  CW := Canvas.TextWidth(BtnGlyph);
  SetCanvasFont(Canvas, 10, True, Fg);
  TW := Canvas.TextWidth(BtnText);
  X := BtnR.Left + ((BtnR.Right - BtnR.Left) - (CW + DIP(7) + TW)) div 2;
  DrawIconAt(Canvas, X, BtnR.Top, CW + DIP(4), BtnR.Bottom - BtnR.Top, BtnGlyph, 9, Fg, taLeftJustify);
  DrawTextEx(Canvas, X + CW + DIP(7), BtnR.Top, TW + DIP(4), BtnR.Bottom - BtnR.Top, BtnText, taLeftJustify, tlCenter, False);
  AddRegion(BtnR.Left, BtnR.Top, BtnR.Right, BtnR.Bottom, 1, 0, 0);

  for I := 0 to 2 do
  begin
    SegR.Left := SR.Left + I * (DIP(234) div 3);
    SegR.Right := SegR.Left + (DIP(234) div 3);
    if I = ActiveSeg then
      DrawTextAt(Canvas, SegR.Left, SR.Top, SegR.Right - SegR.Left, SR.Bottom - SR.Top, ModeSegNames[I], 9, True, COL_WHITE, taCenter)
    else
    begin
      if IsHoverAction(2 + I) then
        Fg := COL_WHITE
      else
        Fg := TColor($00C8D4E6);
      DrawTextAt(Canvas, SegR.Left, SR.Top, SegR.Right - SegR.Left, SR.Bottom - SR.Top, ModeSegNames[I], 9, False, Fg, taCenter);
    end;
    AddRegion(SegR.Left, SR.Top, SegR.Right, SR.Bottom, 2 + I, 0, 0);
  end;

  { ---------- Stats row ---------- }
  StatsY := TopY + HeroH + DIP(16);
  StatsH := DIP(108);
  Gap := DIP(14);
  CardW := (W - 3 * Gap) div 4;
  DrawStatCard(M, '下载速度', FormatSpeed(FDownRate), GLYPH_DOWNLOAD, COL_TEAL, COL_GREEN_SOFT);
  DrawStatCard(M + (CardW + Gap), '上传速度', FormatSpeed(FUpRate), GLYPH_UPLOAD, COL_AMBER, COL_AMBER_SOFT);
  DrawStatCard(M + (CardW + Gap) * 2, '活动连接', IntToStr(Length(FConn.Items)), GLYPH_LINK, COL_ACCENT_TEXT, COL_ACCENT_SOFT);
  DrawStatCard(M + (CardW + Gap) * 3, '内存占用', FormatBytes(FConn.Memory), GLYPH_CHIP, COL_PURPLE, COL_PURPLE_SOFT);

  { ---------- Bottom row ---------- }
  StatsBottom := StatsY + StatsH;
  BottomY := StatsBottom + DIP(16);
  BottomH := Height - BottomY - DIP(18);
  if BottomH < DIP(150) then BottomH := DIP(150);
  ChartW := (W - DIP(16)) * 2 div 3;
  InfoW := W - ChartW - DIP(16);

  // ----- chart card -----
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, M, BottomY, ChartW, BottomH, DIP(16), COL_SURFACE);
    DrawRoundRect(G, M, BottomY, ChartW - 1, BottomH - 1, DIP(16), 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, M + DIP(20), BottomY + DIP(14), DIP(200), DIP(24), '实时流量', 11, True, COL_TEXT);
  DrawTextAt(Canvas, M + DIP(20), BottomY + DIP(37), DIP(200), DIP(20), '最近 60 秒 · 每秒采样', 8, False, COL_MUTED);

  // legend (right aligned)
  Cur := '上传 ' + FormatSpeed(FUpRate);
  SetCanvasFont(Canvas, 9, False, COL_AMBER);
  TW := Canvas.TextWidth(Cur) + DIP(14);
  X := M + ChartW - DIP(20) - TW;
  DrawLegend(X, BottomY + DIP(28), Cur, COL_AMBER);
  Cur := '下载 ' + FormatSpeed(FDownRate);
  SetCanvasFont(Canvas, 9, False, COL_TEAL);
  I := Canvas.TextWidth(Cur) + DIP(14);
  DrawLegend(X - I - DIP(14), BottomY + DIP(28), Cur, COL_TEAL);

  // chart plot
  PlotL := M + DIP(20);
  PlotT := BottomY + DIP(66);
  PlotR := M + ChartW - DIP(20);
  PlotB := BottomY + BottomH - DIP(28);
  PlotW := PlotR - PlotL;
  PlotH := PlotB - PlotT;
  if (PlotW > DIP(40)) and (PlotH > DIP(30)) then
  begin
    MaxVal := 0;
    for I := 0 to FSampleCount - 1 do
    begin
      if FSamplesDown[I] > MaxVal then MaxVal := FSamplesDown[I];
      if FSamplesUp[I] > MaxVal then MaxVal := FSamplesUp[I];
    end;
    MaxVal := NiceCeil(MaxVal);
    if MaxVal < 1024 then MaxVal := 1024;

    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      // horizontal grid lines
      for I := 0 to 3 do
      begin
        PY := PlotT + Round((PlotB - PlotT) * I / 3);
        FillRect(G, PlotL, PY, PlotW, 1, COL_BORDER, 120);
      end;
      GfxEnd(G);
    end;
    DrawTextAt(Canvas, PlotL + DIP(4), PlotT - DIP(4), DIP(120), DIP(18), FormatSpeed(MaxVal), 8, False, COL_MUTED);
    DrawTextAt(Canvas, PlotL, PlotB + DIP(4), DIP(100), DIP(18), '60 秒前', 8, False, COL_MUTED);
    DrawTextAt(Canvas, PlotR - DIP(100), PlotB + DIP(4), DIP(100), DIP(18), '现在', 8, False, COL_MUTED, taRightJustify);

    if FSampleCount > 0 then
    begin
      Samples := FSampleCount;
      SetLength(PtsDown, Samples + 2);
      SetLength(PtsUp, Samples + 2);
      for I := 0 to Samples - 1 do
      begin
        PX := PlotR - Round((Samples - 1 - I) * PlotW / 59.0);
        V := FSamplesDown[I];
        if V > MaxVal then V := MaxVal;
        PY := PlotB - Round(V / MaxVal * PlotH);
        V := FSamplesUp[I];
        if V > MaxVal then V := MaxVal;
        PY2 := PlotB - Round(V / MaxVal * PlotH);
        PtsDown[I + 1].X := PX;
        PtsDown[I + 1].Y := PY;
        PtsUp[I + 1].X := PX;
        PtsUp[I + 1].Y := PY2;
      end;
      // close polygons to baseline
      PtsDown[0].X := PtsDown[1].X;
      PtsDown[0].Y := PlotB;
      PtsDown[Samples + 1].X := PtsDown[Samples].X;
      PtsDown[Samples + 1].Y := PlotB;
      PtsUp[0].X := PtsUp[1].X;
      PtsUp[0].Y := PlotB;
      PtsUp[Samples + 1].X := PtsUp[Samples].X;
      PtsUp[Samples + 1].Y := PlotB;

      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        if Samples >= 2 then
        begin
          FillPolygon(G, PtsDown, COL_TEAL, 38);
          FillPolygon(G, PtsUp, COL_AMBER, 26);
        end;
        GfxEnd(G);
      end;
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        for I := 0 to Samples - 2 do
        begin
          DrawLine(G, PtsDown[I + 1].X, PtsDown[I + 1].Y, PtsDown[I + 2].X, PtsDown[I + 2].Y, 2, COL_TEAL, 255);
          DrawLine(G, PtsUp[I + 1].X, PtsUp[I + 1].Y, PtsUp[I + 2].X, PtsUp[I + 2].Y, 2, COL_AMBER, 255);
        end;
        // end dots
        FillCircle(G, PtsDown[Samples].X, PtsDown[Samples].Y, DIP(3), COL_TEAL);
        FillCircle(G, PtsUp[Samples].X, PtsUp[Samples].Y, DIP(3), COL_AMBER);
        GfxEnd(G);
      end;
    end
    else
      DrawTextAt(Canvas, PlotL, PlotT, PlotW, PlotH, '暂无流量数据', 9, False, COL_MUTED, taCenter);
  end;

  // ----- info card -----
  X := M + ChartW + DIP(16);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, X, BottomY, InfoW, BottomH, DIP(16), COL_SURFACE);
    DrawRoundRect(G, X, BottomY, InfoW - 1, BottomH - 1, DIP(16), 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, X + DIP(20), BottomY + DIP(14), InfoW - DIP(100), DIP(24), '当前配置', 11, True, COL_TEXT);
  LinkR.Left := X + InfoW - DIP(78);
  LinkR.Top := BottomY + DIP(12);
  LinkR.Right := X + InfoW - DIP(14);
  LinkR.Bottom := LinkR.Top + DIP(28);
  if IsHoverAction(5) then
    Fg := COL_ACCENT_HOVER
  else
    Fg := COL_ACCENT_TEXT;
  DrawTextAt(Canvas, LinkR.Left, LinkR.Top, LinkR.Right - LinkR.Left, LinkR.Bottom - LinkR.Top,
    '管理 →', 9, True, Fg, taRightJustify);
  AddRegion(LinkR.Left, LinkR.Top, LinkR.Right, LinkR.Bottom, 5, 0, 0);

  Rows[0][0] := '当前配置'; Rows[0][1] := ProfileName;
  Rows[1][0] := '运行模式'; Rows[1][1] := ModeDisplay(Mode);
  Rows[2][0] := '混合端口'; Rows[2][1] := IntToStr(FCore.Settings.MixedPort);
  Rows[3][0] := '控制接口'; Rows[3][1] := '127.0.0.1:' + IntToStr(FCore.Settings.ControllerPort);
  Rows[4][0] := '系统代理'; if ProxyOn then Rows[4][1] := '已开启' else Rows[4][1] := '未开启';
  Rows[5][0] := '核心版本'; if Run and (FCore.Version <> '') then Rows[5][1] := 'Concord ' + FCore.Version else Rows[5][1] := '未运行';
  Rows[6][0] := '运行时长';
  if Run and (FCore.StartTick > 0) then
    Rows[6][1] := FormatDuration((GetTickCount64 - FCore.StartTick) div 1000)
  else
    Rows[6][1] := '—';

  RowH := (BottomH - DIP(54) - DIP(16)) div 7;
  if RowH < DIP(22) then RowH := DIP(22);
  if RowH > DIP(36) then RowH := DIP(36);
  RowY := BottomY + DIP(52);
  for I := 0 to 6 do
  begin
    if I > 0 then
    begin
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillRect(G, X + DIP(20), RowY, InfoW - DIP(40), 1, COL_BORDER_SOFT, 160);
        GfxEnd(G);
      end;
    end;
    LabelW := DIP(68);
    DrawTextAt(Canvas, X + DIP(20), RowY, LabelW, RowH, Rows[I][0], 9, False, COL_SUBTEXT);
    if I = 4 then
    begin
      if ProxyOn then
        Fg := COL_GREEN
      else
        Fg := COL_MUTED;
    end
    else
      Fg := COL_TEXT;
    DrawTextAt(Canvas, X + DIP(20) + LabelW, RowY, InfoW - DIP(40) - LabelW, RowH, Rows[I][1], 9, True, Fg, taRightJustify);
    Inc(RowY, RowH);
  end;

  ValidateHover;
end;

end.
