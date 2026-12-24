unit ubaseview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx, umodel;

type
  TViewRegion = record
    R: TRect;
    Action: Integer;
    A: Integer;
    B: Integer;
    Param: string;
  end;

  TViewNotifyEvent = procedure(const Msg: string; Kind: TLogKind) of object;

  TBaseView = class(TCustomControl)
  protected
    FRegions: array of TViewRegion;
    FHoverRegion: Integer;
    procedure ClearRegions;
    procedure AddRegion(X1, Y1, X2, Y2, AAction, A, B: Integer; const AParam: string = '');
    function FindRegionAt(X, Y: Integer): Integer;
    function FindRegionByAction(AAction: Integer): Integer;
    function IsHoverAction(AAction: Integer): Boolean;
    procedure ValidateHover;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure Click; override;
    procedure DoRegionClick(Index: Integer); virtual;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

function DelayText(D: Integer): string;
function DelayColor(D: Integer): TColor;
function DelaySoftColor(D: Integer): TColor;
function GroupKindLabel(const Kind: string): string;
function NodeKindLabel(const Kind: string): string;
function KindColor(const Kind: string): TColor;
function RuleTypeLabel(const T: string): string;
function PolicyColor(const Name: string): TColor;
procedure DrawScrollbar(G: TGpGraphics; X, Top, TrackH, ContentH, ViewH, Scroll: Integer);
procedure DrawPill(G: TGpGraphics; Canvas: TCanvas; X, Y, W, H: Integer; Bg, Fg: TColor;
  const Text: string; FontSize: Integer = 8; Bold: Boolean = True; LeftAligned: Boolean = False);

implementation

function DelayText(D: Integer): string;
begin
  if D > 0 then Result := IntToStr(D) + ' ms'
  else if D < 0 then Result := '超时'
  else Result := '未测速';
end;

function DelayColor(D: Integer): TColor;
begin
  if D > 0 then
  begin
    if D <= 80 then Result := COL_GREEN
    else if D <= 180 then Result := COL_AMBER
    else if D <= 350 then Result := COL_AMBER
    else Result := COL_RED;
  end
  else if D < 0 then Result := COL_RED
  else Result := COL_MUTED;
end;

function DelaySoftColor(D: Integer): TColor;
begin
  if D > 0 then
  begin
    if D <= 180 then Result := COL_GREEN_SOFT
    else if D <= 350 then Result := COL_AMBER_SOFT
    else Result := COL_RED_SOFT;
  end
  else if D < 0 then Result := COL_RED_SOFT
  else Result := COL_SURFACE2;
end;

function GroupKindLabel(const Kind: string): string;
var
  K: string;
begin
  K := LowerCase(Kind);
  if K = 'selector' then Result := '手动选择'
  else if K = 'urltest' then Result := '自动测速'
  else if K = 'fallback' then Result := '故障转移'
  else if K = 'loadbalance' then Result := '负载均衡'
  else if K = 'relay' then Result := '链式代理'
  else if K = 'smart' then Result := '智能选择'
  else Result := Kind;
end;

function NodeKindLabel(const Kind: string): string;
var
  K: string;
begin
  K := LowerCase(Kind);
  if K = 'direct' then Result := 'DIRECT'
  else if K = 'reject' then Result := 'REJECT'
  else if K = 'rejectdrop' then Result := 'REJECT-DROP'
  else if K = 'selector' then Result := '代理组'
  else if K = 'urltest' then Result := '自动组'
  else if K = 'fallback' then Result := '故障转移'
  else if K = 'loadbalance' then Result := '负载均衡'
  else if K = 'relay' then Result := '链式代理'
  else if K = 'shadowsocks' then Result := 'SS'
  else if K = 'shadowsocksr' then Result := 'SSR'
  else if K = 'vmess' then Result := 'VMess'
  else if K = 'vless' then Result := 'VLESS'
  else if K = 'trojan' then Result := 'Trojan'
  else if K = 'hysteria' then Result := 'Hysteria'
  else if K = 'hysteria2' then Result := 'Hysteria2'
  else if K = 'tuic' then Result := 'TUIC'
  else if K = 'wireguard' then Result := 'WireGuard'
  else if K = 'socks5' then Result := 'SOCKS5'
  else if K = 'http' then Result := 'HTTP'
  else if K = 'snell' then Result := 'Snell'
  else if K = 'anytls' then Result := 'AnyTLS'
  else if K = 'mieru' then Result := 'Mieru'
  else Result := Kind;
end;

function KindColor(const Kind: string): TColor;
var
  K: string;
begin
  K := LowerCase(Kind);
  if (K = 'direct') or (K = 'selector') then Result := COL_GREEN
  else if (K = 'reject') or (K = 'rejectdrop') then Result := COL_RED
  else if K = 'vmess' then Result := COL_ACCENT
  else if K = 'vless' then Result := COL_ACCENT_TEXT
  else if K = 'trojan' then Result := COL_PURPLE
  else if K = 'shadowsocks' then Result := COL_AMBER
  else if K = 'shadowsocksr' then Result := COL_AMBER
  else if (K = 'hysteria') or (K = 'hysteria2') then Result := COL_TEAL
  else if K = 'tuic' then Result := COL_TEAL
  else if K = 'wireguard' then Result := COL_PURPLE
  else if K = 'urltest' then Result := COL_TEAL
  else if K = 'fallback' then Result := COL_AMBER
  else if K = 'loadbalance' then Result := COL_PURPLE
  else Result := COL_SUBTEXT;
end;

function RuleTypeLabel(const T: string): string;
var
  K: string;
begin
  K := LowerCase(T);
  if K = 'domain' then Result := '域名'
  else if K = 'domainsuffix' then Result := '域名后缀'
  else if K = 'domainkeyword' then Result := '域名关键字'
  else if K = 'domainregex' then Result := '域名正则'
  else if K = 'domainwildcard' then Result := '域名通配'
  else if K = 'ipcidr' then Result := 'IP 段'
  else if K = 'srcipcidr' then Result := '源 IP 段'
  else if K = 'geoip' then Result := '地区 IP'
  else if K = 'geosite' then Result := '地区域名'
  else if K = 'ruleset' then Result := '规则集'
  else if K = 'match' then Result := '最终匹配'
  else if K = 'processname' then Result := '进程名'
  else if K = 'processpath' then Result := '进程路径'
  else if K = 'dstport' then Result := '目标端口'
  else if K = 'srcport' then Result := '源端口'
  else if K = 'network' then Result := '网络类型'
  else if K = 'logic' then Result := '逻辑规则'
  else if K = 'subrule' then Result := '子规则'
  else if K = 'inuser' then Result := '入站用户'
  else if K = 'inname' then Result := '入站名称'
  else if K = 'intype' then Result := '入站类型'
  else Result := T;
end;

function PolicyColor(const Name: string): TColor;
var
  U: string;
begin
  U := UpperCase(Name);
  if U = 'DIRECT' then Result := COL_GREEN
  else if (U = 'REJECT') or (U = 'REJECT-DROP') then Result := COL_RED
  else if U = 'PASS' then Result := COL_MUTED
  else if (U = 'GLOBAL') or (U = 'COMPATIBLE') then Result := COL_ACCENT_TEXT
  else Result := COL_PURPLE;
end;

procedure DrawScrollbar(G: TGpGraphics; X, Top, TrackH, ContentH, ViewH, Scroll: Integer);
var
  ThumbH, ThumbY, MaxScroll: Integer;
begin
  if (G = nil) or (ContentH <= ViewH) or (TrackH <= 0) or (ViewH <= 0) then Exit;
  ThumbH := Round(TrackH * (ViewH / ContentH));
  if ThumbH < DIP(34) then ThumbH := DIP(34);
  if ThumbH > TrackH then ThumbH := TrackH;
  MaxScroll := ContentH - ViewH;
  if MaxScroll <= 0 then MaxScroll := 1;
  ThumbY := Top + Round((TrackH - ThumbH) * (Scroll / MaxScroll));
  FillRoundRect(G, X, ThumbY, DIP(5), ThumbH, DIP(3), COL_SCROLL, 230);
end;

procedure DrawPill(G: TGpGraphics; Canvas: TCanvas; X, Y, W, H: Integer; Bg, Fg: TColor;
  const Text: string; FontSize: Integer; Bold: Boolean; LeftAligned: Boolean);
begin
  if G <> nil then
    FillRoundRect(G, X, Y, W, H, H div 2, Bg);
  SetCanvasFont(Canvas, FontSize, Bold, Fg);
  if LeftAligned then
    DrawTextEx(Canvas, X + DIP(10), Y, W - DIP(16), H, Text, taLeftJustify, tlCenter, True)
  else
    DrawTextEx(Canvas, X, Y, W, H, Text, taCenter, tlCenter, True);
end;

{ ---------------- TBaseView ---------------- }

constructor TBaseView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
  Color := COL_BG;
  FHoverRegion := -1;
  SetLength(FRegions, 0);
end;

procedure TBaseView.ClearRegions;
begin
  SetLength(FRegions, 0);
end;

procedure TBaseView.AddRegion(X1, Y1, X2, Y2, AAction, A, B: Integer; const AParam: string);
var
  N: Integer;
begin
  N := Length(FRegions);
  SetLength(FRegions, N + 1);
  FRegions[N].R.Left := X1;
  FRegions[N].R.Top := Y1;
  FRegions[N].R.Right := X2;
  FRegions[N].R.Bottom := Y2;
  FRegions[N].Action := AAction;
  FRegions[N].A := A;
  FRegions[N].B := B;
  FRegions[N].Param := AParam;
end;

function TBaseView.FindRegionAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  for I := High(FRegions) downto 0 do
    if (X >= FRegions[I].R.Left) and (X < FRegions[I].R.Right) and
       (Y >= FRegions[I].R.Top) and (Y < FRegions[I].R.Bottom) then
      Exit(I);
  Result := -1;
end;

function TBaseView.FindRegionByAction(AAction: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FRegions) do
    if FRegions[I].Action = AAction then Exit(I);
  Result := -1;
end;

function TBaseView.IsHoverAction(AAction: Integer): Boolean;
begin
  Result := (FHoverRegion >= 0) and (FHoverRegion = FindRegionByAction(AAction));
end;

procedure TBaseView.ValidateHover;
begin
  if FHoverRegion >= Length(FRegions) then
    FHoverRegion := -1;
end;

procedure TBaseView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  R: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  R := FindRegionAt(X, Y);
  if R <> FHoverRegion then
  begin
    FHoverRegion := R;
    if R >= 0 then Cursor := crHandPoint else Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TBaseView.MouseLeave;
begin
  inherited MouseLeave;
  if FHoverRegion <> -1 then
  begin
    FHoverRegion := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TBaseView.Click;
var
  P: TPoint;
  Idx: Integer;
begin
  P := ClientToScreen(Types.Point(0, 0));
  Idx := FindRegionAt(Mouse.CursorPos.X - P.X, Mouse.CursorPos.Y - P.Y);
  if Idx >= 0 then
    DoRegionClick(Idx);
end;

procedure TBaseView.DoRegionClick(Index: Integer);
begin
end;

function TBaseView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
end;

end.
