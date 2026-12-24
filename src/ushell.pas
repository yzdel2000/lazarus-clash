unit ushell;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx;

type
  TSidebar = class(TCustomControl)
  private
    FActive: Integer;
    FHover: Integer;      // 0..6 nav, 7 = core status card, -1 none
    FRunning: Boolean;
    FVersion: string;
    FLogoIcon: HICON;
    FOnNavigate: TNotifyEvent;
    FOnCoreClick: TNotifyEvent;
    function NavRect(Index: Integer): TRect;
    function StatusRect: TRect;
    function ItemAt(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure Click; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetActive(AIndex: Integer);
    procedure SetCoreState(ARunning: Boolean);
    procedure SetVersion(const AVersion: string);
    property ActiveIndex: Integer read FActive;
    property OnNavigate: TNotifyEvent read FOnNavigate write FOnNavigate;
    property OnCoreClick: TNotifyEvent read FOnCoreClick write FOnCoreClick;
  end;

  THeaderBar = class(TCustomControl)
  private
    FTitle: string;
    FSubtitle: string;
    FCoreRunning: Boolean;
    FProxyOn: Boolean;
    FBusy: Boolean;
    FHover: Integer; // 1 proxy, 2 core, 0 none
    FOnProxyClick: TNotifyEvent;
    FOnCoreClick: TNotifyEvent;
    function CoreRect: TRect;
    function SwitchRect: TRect;
    function ProxyRegion: TRect;
    function ItemAt(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure Click; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetPage(const ATitle, ASubtitle: string);
    procedure SetState(ARunning, AProxyOn, ABusy: Boolean);
    property OnProxyClick: TNotifyEvent read FOnProxyClick write FOnProxyClick;
    property OnCoreClick: TNotifyEvent read FOnCoreClick write FOnCoreClick;
  end;

implementation

const
  NavCount = 7;
  NavNames: array[0..NavCount - 1] of string =
    ('仪表盘', '代理', '订阅', '连接', '规则', '日志', '设置');
  NavGlyphs: array[0..NavCount - 1] of string =
    (GLYPH_HOME, GLYPH_GLOBE, GLYPH_DOC, GLYPH_LINK, GLYPH_LIST, GLYPH_HISTORY, GLYPH_SETTINGS);

{ ---------------- TSidebar ---------------- }

constructor TSidebar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
  Color := COL_SIDEBAR;
  FActive := 0;
  FHover := -1;
  FRunning := False;
  FVersion := '';
  FLogoIcon := LoadAppIconHandle(DIP(42));
end;

destructor TSidebar.Destroy;
begin
  if FLogoIcon <> 0 then
    DestroyIcon(FLogoIcon);
  inherited Destroy;
end;

function TSidebar.NavRect(Index: Integer): TRect;
begin
  Result.Left := DIP(14);
  Result.Right := Width - DIP(14);
  Result.Top := DIP(134) + Index * DIP(50);
  Result.Bottom := Result.Top + DIP(46);
end;

function TSidebar.StatusRect: TRect;
begin
  Result.Left := DIP(14);
  Result.Right := Width - DIP(14);
  Result.Bottom := Height - DIP(20);
  Result.Top := Result.Bottom - DIP(72);
end;

function TSidebar.ItemAt(X, Y: Integer): Integer;
var
  I: Integer;
  R: TRect;
begin
  Result := -1;
  for I := 0 to NavCount - 1 do
  begin
    R := NavRect(I);
    if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
      Exit(I);
  end;
  R := StatusRect;
  if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    Result := 7;
end;

procedure TSidebar.SetActive(AIndex: Integer);
begin
  if AIndex < 0 then AIndex := 0;
  if AIndex >= NavCount then AIndex := NavCount - 1;
  if FActive <> AIndex then
  begin
    FActive := AIndex;
    Invalidate;
  end;
end;

procedure TSidebar.SetCoreState(ARunning: Boolean);
begin
  if FRunning <> ARunning then
  begin
    FRunning := ARunning;
    Invalidate;
  end;
end;

procedure TSidebar.SetVersion(const AVersion: string);
begin
  if FVersion <> AVersion then
  begin
    FVersion := AVersion;
    Invalidate;
  end;
end;

procedure TSidebar.Paint;
var
  G: TGpGraphics;
  R, LR: TRect;
  I, Y, TX: Integer;
  Bg, Fg, Ic: TColor;
  DotColor, Glow: TColor;
  Title, Sub: string;
  LogoR: Integer;
begin
  Canvas.Brush.Color := COL_SIDEBAR;
  Canvas.FillRect(ClientRect);

  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    // right border
    FillRect(G, Width - 1, 0, 1, Height, COL_BORDER_SOFT);
    // divider
    FillRect(G, DIP(22), DIP(92), Width - DIP(44), 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;
  DrawAppIconHandle(Canvas, DIP(22), DIP(26), DIP(42), FLogoIcon);
  DrawTextAt(Canvas, DIP(74), DIP(24), Width - DIP(88), DIP(26), APP_NAME, 13, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, False);
  DrawTextAt(Canvas, DIP(74), DIP(48), Width - DIP(88), DIP(20), 'v' + APP_VERSION + '  ·  Concord', 8, False, COL_MUTED, taLeftJustify, UiFontName, tlCenter, False);

  DrawTextAt(Canvas, DIP(26), DIP(106), DIP(120), DIP(20), '控制台', 8, True, COL_MUTED, taLeftJustify, UiFontName, tlCenter, False);

  for I := 0 to NavCount - 1 do
  begin
    R := NavRect(I);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      if I = FActive then
      begin
        FillRoundRect(G, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, DIP(11), COL_NAV_ACTIVE);
        FillRoundRect(G, R.Left, R.Top + DIP(12), DIP(3), (R.Bottom - R.Top) - DIP(24), DIP(2), COL_ACCENT);
      end
      else if (FHover = I) then
        FillRoundRect(G, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, DIP(11), COL_NAV_HOVER);
      GfxEnd(G);
    end;

    if I = FActive then
    begin
      Ic := COL_ACCENT_TEXT;
      Fg := COL_TEXT;
    end
    else
    begin
      Ic := COL_SUBTEXT;
      Fg := COL_SUBTEXT;
    end;
    if (FHover = I) and (I <> FActive) then Fg := COL_TEXT;

    TX := R.Left + DIP(15);
    DrawIconAt(Canvas, TX, R.Top, DIP(24), R.Bottom - R.Top, NavGlyphs[I], 12, Ic);
    DrawTextAt(Canvas, TX + DIP(34), R.Top, (R.Right - R.Left) - DIP(60), R.Bottom - R.Top,
      NavNames[I], 10, I = FActive, Fg);
    if I = FActive then
    begin
      G := GfxBegin(Canvas);
      if G <> nil then
      begin
        FillCircle(G, R.Right - DIP(17), (R.Top + R.Bottom) div 2, DIP(3), COL_ACCENT);
        GfxEnd(G);
      end;
    end;
  end;

  // core status card
  R := StatusRect;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if FHover = 7 then Bg := COL_CARD_HOVER else Bg := COL_SURFACE;
    FillRoundRect(G, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, DIP(14), Bg);
    DrawRoundRect(G, R.Left, R.Top, (R.Right - R.Left) - 1, (R.Bottom - R.Top) - 1, DIP(14), 1, COL_BORDER_SOFT);
    if FRunning then
    begin
      DotColor := COL_GREEN;
      Glow := COL_GREEN;
    end
    else
    begin
      DotColor := COL_MUTED;
      Glow := COL_MUTED;
    end;
    FillCircle(G, R.Left + DIP(22), R.Top + DIP(25), DIP(9), Glow, 34);
    FillCircle(G, R.Left + DIP(22), R.Top + DIP(25), DIP(4), DotColor);
    GfxEnd(G);
  end;

  if FRunning then
  begin
    Title := '核心运行中';
    if FVersion <> '' then
      Sub := FVersion + ' · 点击停止'
    else
      Sub := '点击停止核心';
  end
  else
  begin
    Title := '核心已停止';
    Sub := '点击启动核心';
  end;

  DrawTextAt(Canvas, R.Left + DIP(40), R.Top + DIP(12), (R.Right - R.Left) - DIP(58), DIP(24),
    Title, 10, True, COL_TEXT);
  DrawTextAt(Canvas, R.Left + DIP(40), R.Top + DIP(36), (R.Right - R.Left) - DIP(56), DIP(22),
    Sub, 8, False, COL_SUBTEXT);
  DrawIconAt(Canvas, R.Right - DIP(30), R.Top, DIP(22), R.Bottom - R.Top, GLYPH_CHEVRON_RIGHT, 8, COL_MUTED, taRightJustify);

  // bottom version label
  LR.Left := 0;
  LR.Right := Width;
  LR.Bottom := Height - DIP(4);
  LR.Top := Height - DIP(18);
  DrawTextAt(Canvas, 0, LR.Top, Width, LR.Bottom - LR.Top, 'Lazarus LCL · Win64', 7, False, COL_MUTED, taCenter);
end;

procedure TSidebar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  H: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  H := ItemAt(X, Y);
  if H <> FHover then
  begin
    FHover := H;
    if H >= 0 then Cursor := crHandPoint else Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TSidebar.MouseLeave;
begin
  inherited MouseLeave;
  if FHover <> -1 then
  begin
    FHover := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TSidebar.Click;
var
  P: TPoint;
  H: Integer;
begin
  P := ClientToScreen(Types.Point(0, 0));
  H := ItemAt(Mouse.CursorPos.X - P.X, Mouse.CursorPos.Y - P.Y);
  if H = 7 then
  begin
    if Assigned(FOnCoreClick) then FOnCoreClick(Self);
  end
  else if (H >= 0) and (H < NavCount) then
  begin
    if H <> FActive then
    begin
      FActive := H;
      Invalidate;
      if Assigned(FOnNavigate) then FOnNavigate(Self);
    end;
  end;
end;

{ ---------------- THeaderBar ---------------- }

constructor THeaderBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
  Color := COL_BG;
  FTitle := '仪表盘';
  FSubtitle := '';
  FHover := 0;
end;

function THeaderBar.CoreRect: TRect;
begin
  Result.Right := Width - DIP(28);
  Result.Left := Result.Right - DIP(122);
  Result.Top := (Height - DIP(38)) div 2;
  Result.Bottom := Result.Top + DIP(38);
end;

function THeaderBar.SwitchRect: TRect;
begin
  Result.Right := CoreRect.Left - DIP(32);
  Result.Left := Result.Right - DIP(46);
  Result.Top := (Height - DIP(26)) div 2;
  Result.Bottom := Result.Top + DIP(26);
end;

function THeaderBar.ProxyRegion: TRect;
var
  S: TRect;
begin
  S := SwitchRect;
  Result := S;
  Result.Left := S.Left - DIP(92);
  Result.Top := 0;
  Result.Bottom := Height;
  Result.Right := S.Right + DIP(6);
end;

function THeaderBar.ItemAt(X, Y: Integer): Integer;
var
  R: TRect;
begin
  Result := 0;
  R := CoreRect;
  if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    Exit(2);
  R := ProxyRegion;
  if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    Exit(1);
end;

procedure THeaderBar.SetPage(const ATitle, ASubtitle: string);
begin
  if (FTitle <> ATitle) or (FSubtitle <> ASubtitle) then
  begin
    FTitle := ATitle;
    FSubtitle := ASubtitle;
    Invalidate;
  end;
end;

procedure THeaderBar.SetState(ARunning, AProxyOn, ABusy: Boolean);
begin
  if (FCoreRunning <> ARunning) or (FProxyOn <> AProxyOn) or (FBusy <> ABusy) then
  begin
    FCoreRunning := ARunning;
    FProxyOn := AProxyOn;
    FBusy := ABusy;
    Invalidate;
  end;
end;

procedure THeaderBar.Paint;
var
  G: TGpGraphics;
  R, CR, SR, PR: TRect;
  Bg, Fg, Border, Track, KnobCol: TColor;
  HasBorder: Boolean;
  LabelText: string;
  LabelColor: TColor;
  Cap: string;
  CapGlyph: string;
  Fg2, Ic: TColor;
  TX, IconW, TextW, Gap, TotalW: Integer;
  CY: Integer;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRect(G, 0, Height - 1, Width, 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;

  DrawTextAt(Canvas, DIP(28), DIP(16), Width - DIP(390), DIP(36), FTitle, 20, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
  DrawTextAt(Canvas, DIP(28), DIP(52), Width - DIP(390), DIP(22), FSubtitle, 9, False, COL_SUBTEXT, taLeftJustify, UiFontName, tlCenter, True);

  CR := CoreRect;
  SR := SwitchRect;
  PR := ProxyRegion;
  CY := (SR.Top + SR.Bottom) div 2;

  // system proxy label
  LabelText := '系统代理';
  if not FCoreRunning then
    LabelColor := COL_MUTED
  else if FProxyOn then
    LabelColor := COL_TEXT
  else
    LabelColor := COL_SUBTEXT;
  if (FHover = 1) and FCoreRunning then LabelColor := COL_TEXT;
  DrawTextAt(Canvas, PR.Left, 0, SR.Left - DIP(10) - PR.Left, Height, LabelText, 10, FProxyOn,
    LabelColor, taRightJustify);

  // switch
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if FProxyOn and FCoreRunning then
    begin
      if FHover = 1 then Track := COL_ACCENT_HOVER else Track := COL_ACCENT;
    end
    else
    begin
      if (FHover = 1) then Track := COL_BORDER else Track := COL_SURFACE2;
    end;
    FillRoundRect(G, SR.Left, SR.Top, SR.Right - SR.Left, SR.Bottom - SR.Top, (SR.Bottom - SR.Top) div 2, Track);
    if not (FProxyOn and FCoreRunning) then
      DrawRoundRect(G, SR.Left, SR.Top, (SR.Right - SR.Left) - 1, (SR.Bottom - SR.Top) - 1,
        (SR.Bottom - SR.Top) div 2, 1, COL_BORDER);
    if FCoreRunning then KnobCol := COL_WHITE else KnobCol := COL_MUTED;
    if FProxyOn and FCoreRunning then
      FillCircle(G, SR.Right - (SR.Bottom - SR.Top) div 2, CY, (SR.Bottom - SR.Top) div 2 - DIP(3), KnobCol)
    else
      FillCircle(G, SR.Left + (SR.Bottom - SR.Top) div 2, CY, (SR.Bottom - SR.Top) div 2 - DIP(3), KnobCol);
    GfxEnd(G);
  end;

  // core button
  Bg := COL_ACCENT;
  Fg := COL_WHITE;
  Border := COL_BORDER;
  HasBorder := False;
  Cap := '启动核心';
  CapGlyph := GLYPH_PLAY;
  if FBusy then
  begin
    Bg := COL_SURFACE2;
    Fg := COL_MUTED;
    Cap := '处理中…';
    CapGlyph := GLYPH_SYNC;
  end
  else if FCoreRunning then
  begin
    Cap := '停止核心';
    CapGlyph := GLYPH_STOP;
    Fg := COL_TEXT;
    if FHover = 2 then
    begin
      Bg := COL_RED_SOFT;
      Fg := COL_RED;
      HasBorder := True;
      Border := COL_RED;
    end
    else
    begin
      Bg := COL_SURFACE2;
      HasBorder := True;
      Border := COL_BORDER;
    end;
  end
  else
  begin
    if FHover = 2 then Bg := COL_ACCENT_HOVER;
  end;

  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, CR.Left, CR.Top, CR.Right - CR.Left, CR.Bottom - CR.Top, DIP(11), Bg);
    if HasBorder then
      DrawRoundRect(G, CR.Left, CR.Top, (CR.Right - CR.Left) - 1, (CR.Bottom - CR.Top) - 1, DIP(11), 1, Border);
    GfxEnd(G);
  end;

  SetIconFont(Canvas, 9, Fg);
  IconW := Canvas.TextWidth(CapGlyph);
  SetCanvasFont(Canvas, 10, True, Fg);
  TextW := Canvas.TextWidth(Cap);
  Gap := DIP(7);
  TotalW := IconW + Gap + TextW;
  TX := CR.Left + ((CR.Right - CR.Left) - TotalW) div 2;
  DrawIconAt(Canvas, TX, CR.Top, IconW + DIP(4), CR.Bottom - CR.Top, CapGlyph, 9, Fg, taLeftJustify);
  DrawTextEx(Canvas, TX + IconW + Gap, CR.Top, TextW + DIP(4), CR.Bottom - CR.Top, Cap, taLeftJustify, tlCenter, False);
end;

procedure THeaderBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  H: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  H := ItemAt(X, Y);
  if H <> FHover then
  begin
    FHover := H;
    if H > 0 then Cursor := crHandPoint else Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THeaderBar.MouseLeave;
begin
  inherited MouseLeave;
  if FHover <> 0 then
  begin
    FHover := 0;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THeaderBar.Click;
var
  P: TPoint;
  H: Integer;
begin
  P := ClientToScreen(Types.Point(0, 0));
  H := ItemAt(Mouse.CursorPos.X - P.X, Mouse.CursorPos.Y - P.Y);
  if H = 1 then
  begin
    if Assigned(FOnProxyClick) then FOnProxyClick(Self);
  end
  else if H = 2 then
  begin
    if Assigned(FOnCoreClick) then FOnCoreClick(Self);
  end;
end;

end.
