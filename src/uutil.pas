unit uutil;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Graphics, Forms, Types, Windows, Math, fpjson, jsonparser;

const
  APP_NAME = 'lazarus-clash';
  APP_VERSION = '1.0.0';

  UI_FONT = 'Microsoft YaHei';
  MONO_FONT = 'Microsoft YaHei';
  ICON_FONT = 'Segoe MDL2 Assets';

  { Icon glyphs from Segoe MDL2 Assets }
  GLYPH_HOME = #$E80F;
  GLYPH_GLOBE = #$E774;
  GLYPH_DOC = #$E8A5;
  GLYPH_LINK = #$E71B;
  GLYPH_LIST = #$E8FD;
  GLYPH_HISTORY = #$E81C;
  GLYPH_SETTINGS = #$E713;
  GLYPH_DOWNLOAD = #$E896;
  GLYPH_UPLOAD = #$E898;
  GLYPH_CHIP = #$E950;
  GLYPH_BOLT = #$E945;
  GLYPH_REFRESH = #$E72C;
  GLYPH_SEARCH = #$E721;
  GLYPH_CHECK = #$E73E;
  GLYPH_CHECK_CIRCLE = #$E930;
  GLYPH_WARNING = #$E7BA;
  GLYPH_ERROR = #$E783;
  GLYPH_INFO = #$E946;
  GLYPH_FOLDER_OPEN = #$E838;
  GLYPH_FOLDER = #$E8B7;
  GLYPH_CANCEL = #$E711;
  GLYPH_COPY = #$E8C8;
  GLYPH_CHEVRON_DOWN = #$E70D;
  GLYPH_CHEVRON_RIGHT = #$E76C;
  GLYPH_LOCK = #$E72E;
  GLYPH_PLAY = #$E768;
  GLYPH_PAUSE = #$E769;
  GLYPH_STOP = #$E71A;
  GLYPH_DELETE = #$E74D;
  GLYPH_ADD = #$E710;
  GLYPH_SYNC = #$E895;
  GLYPH_IMPORT = #$E8F4;
  GLYPH_TRANSFER = #$E8CB;
  GLYPH_SWAP = #$E8AB;
  GLYPH_PAGE = #$E7C3;
  GLYPH_EDIT = #$E70F;
  GLYPH_SHIELD = #$E7EF;
  GLYPH_SPEED = #$E945;

  { Theme palette. TColor is $00BBGGRR. }
  COL_BG           = TColor($001D1410); // #10141D
  COL_BG_DEEP      = TColor($0018100C); // #0C1018
  COL_SIDEBAR      = TColor($0019110D); // #0D1119
  COL_SURFACE      = TColor($0030211A); // #1A2130
  COL_SURFACE_HI   = TColor($003C2A20); // #202A3C
  COL_SURFACE2     = TColor($00402D23); // #232D40
  COL_INPUT        = TColor($00261A14); // #141A26
  COL_EDITOR       = TColor($001C130F); // #0F131C
  COL_BORDER       = TColor($0048352A); // #2A3548
  COL_BORDER_SOFT  = TColor($003D2C22); // #222C3D
  COL_TEXT         = TColor($00FBF6F3); // #F3F6FB
  COL_SUBTEXT      = TColor($00C2AC9E); // #9EACC2
  COL_MUTED        = TColor($00927A6C); // #6C7A92
  COL_ACCENT       = TColor($00FF8C3F); // #3F8CFF
  COL_ACCENT_HOVER = TColor($00FF9E5C); // #5C9EFF
  COL_ACCENT_SOFT  = TColor($0050301E); // #1E3050
  COL_ACCENT_TEXT  = TColor($00FFB88C); // #8CB8FF
  COL_TEAL         = TColor($00B3D539); // #39D5B3
  COL_GREEN        = TColor($0097DC3D); // #3DDC97
  COL_GREEN_SOFT   = TColor($00313A17); // #173A31
  COL_AMBER        = TColor($0048B6FF); // #FFB648
  COL_AMBER_SOFT   = TColor($001D3544); // #44351D
  COL_RED          = TColor($007463FF); // #FF6374
  COL_RED_SOFT     = TColor($002B2247); // #47222B
  COL_PURPLE       = TColor($00FA8BA7); // #A78BFA
  COL_PURPLE_SOFT  = TColor($0053282D); // #2D2853
  COL_NAV_ACTIVE   = TColor($00452A1A); // #1A2A45
  COL_NAV_HOVER    = TColor($002F1F16); // #161F2F
  COL_HERO_FROM    = TColor($006E3E22); // #223E6E
  COL_HERO_TO      = TColor($0035221A); // #1A2235
  COL_CARD_HOVER   = TColor($00412D22); // #222D41
  COL_SCROLL       = TColor($0062483A); // #3A4862
  COL_WHITE        = TColor($00FFFFFF);
  COL_BLACK        = TColor($00000000);

var
  UiScale: Double = 1.0;
  WorkAreaW: Integer = 1920;
  WorkAreaH: Integer = 1080;
  UiFontName: string = UI_FONT;

function DIP(Px: Integer): Integer; inline;
function DIPF(Px: Double): Double; inline;
procedure InitUiScale;

{ String / file helpers }
function ReadFileText(const Path: string; out Text: string): Boolean;
function WriteFileText(const Path, Text: string): Boolean;
function TrimBOM(const S: string): string;
function StrStartsWith(const S, Prefix: string): Boolean;
function StrEndsWith(const S, Suffix: string): Boolean;
function PosEx(const SubStr, S: string; Offset: Integer): Integer;
function UrlEncode(const S: string): string;
function CleanDisplayName(const S: string): string;
function HtmlEscape(const S: string): string;

{ Formatting }
function FormatBytes(B: Int64): string;
function FormatSpeed(Bps: Double): string;
function FormatDuration(Sec: Int64): string;
function FormatMinuteSpan(Min: Integer): string;
function FormatCount(N: Int64): string;
function NiceCeil(V: Double): Double;
function ClampInt(V, Lo, Hi: Integer): Integer;

{ JSON helpers }
function JStr(O: TJSONObject; const Key: string; const Def: string = ''): string;
function JInt(O: TJSONObject; const Key: string; Def: Int64 = 0): Int64;
function JBool(O: TJSONObject; const Key: string; Def: Boolean = False): Boolean;
function JObj(O: TJSONObject; const Key: string): TJSONObject;
function JArr(O: TJSONObject; const Key: string): TJSONArray;

{ Drawing helpers }
procedure SetCanvasFont(ACanvas: TCanvas; ASize: Integer; ABold: Boolean; AColor: TColor;
  const AFamily: string = UI_FONT);
procedure SetIconFont(ACanvas: TCanvas; ASize: Integer; AColor: TColor);
function DrawTextEx(ACanvas: TCanvas; X, Y, W, H: Integer; const AText: string;
  AAlign: TAlignment = taLeftJustify; ALayout: TTextLayout = tlCenter; AEllipsis: Boolean = True): Boolean;
procedure DrawTextAt(ACanvas: TCanvas; X, Y, W, H: Integer; const AText: string;
  ASize: Integer; ABold: Boolean; AColor: TColor; AAlign: TAlignment = taLeftJustify;
  const AFamily: string = UI_FONT; ALayout: TTextLayout = tlCenter; AEllipsis: Boolean = True);
procedure DrawIconAt(ACanvas: TCanvas; X, Y, W, H: Integer; const AGlyph: string;
  ASize: Integer; AColor: TColor; AAlign: TAlignment = taCenter);

{ App icon helpers (uses Windows icon loader to support PNG-compressed ICO) }
function LoadAppIconHandle(Size: Integer): HICON;
procedure DrawAppIconHandle(ACanvas: TCanvas; X, Y, Size: Integer; AIcon: HICON);

implementation

function DIP(Px: Integer): Integer; inline;
begin
  Result := Round(Px * UiScale);
end;

function DIPF(Px: Double): Double; inline;
begin
  Result := Px * UiScale;
end;

procedure InitUiScale;
var
  DC: HDC;
  DPI: Integer;
  R: TRect;
begin
  DC := GetDC(0);
  try
    DPI := GetDeviceCaps(DC, LOGPIXELSX);
  finally
    ReleaseDC(0, DC);
  end;
  if DPI <= 0 then DPI := 96;
  UiScale := DPI / 96.0;
  if UiScale < 0.75 then UiScale := 0.75;
  if UiScale > 3.0 then UiScale := 3.0;

  R.Left := 0;
  R.Top := 0;
  R.Right := 1920;
  R.Bottom := 1080;
  SystemParametersInfo(SPI_GETWORKAREA, 0, @R, 0);
  WorkAreaW := R.Right - R.Left;
  WorkAreaH := R.Bottom - R.Top;
  if WorkAreaW <= 0 then WorkAreaW := GetSystemMetrics(SM_CXSCREEN);
  if WorkAreaH <= 0 then WorkAreaH := GetSystemMetrics(SM_CYSCREEN);

  if Screen.Fonts.IndexOf(UI_FONT) < 0 then
  begin
    if Screen.Fonts.IndexOf('Microsoft YaHei') >= 0 then
      UiFontName := 'Microsoft YaHei'
    else if Screen.Fonts.IndexOf('Segoe UI') >= 0 then
      UiFontName := 'Segoe UI'
    else
      UiFontName := 'Tahoma';
  end;
end;

function ReadFileText(const Path: string; out Text: string): Boolean;
var
  FS: TFileStream;
  Size: Int64;
begin
  Result := False;
  Text := '';
  try
    if not FileExists(Path) then Exit;
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      Size := FS.Size;
      SetLength(Text, Size);
      if Size > 0 then
        FS.ReadBuffer(Text[1], Size);
      Result := True;
    finally
      FS.Free;
    end;
  except
    Result := False;
    Text := '';
  end;
end;

function WriteFileText(const Path, Text: string): Boolean;
var
  FS: TFileStream;
begin
  Result := False;
  try
    ForceDirectories(ExtractFileDir(Path));
    FS := TFileStream.Create(Path, fmCreate);
    try
      if Length(Text) > 0 then
        FS.WriteBuffer(Text[1], Length(Text));
      Result := True;
    finally
      FS.Free;
    end;
  except
    Result := False;
  end;
end;

function TrimBOM(const S: string): string;
begin
  Result := S;
  if (Length(Result) >= 3) and (Ord(Result[1]) = $EF) and (Ord(Result[2]) = $BB) and (Ord(Result[3]) = $BF) then
    Delete(Result, 1, 3);
end;

function StrStartsWith(const S, Prefix: string): Boolean;
begin
  Result := (Length(S) >= Length(Prefix)) and (Copy(S, 1, Length(Prefix)) = Prefix);
end;

function StrEndsWith(const S, Suffix: string): Boolean;
begin
  Result := (Length(S) >= Length(Suffix)) and
    (Copy(S, Length(S) - Length(Suffix) + 1, Length(Suffix)) = Suffix);
end;

function PosEx(const SubStr, S: string; Offset: Integer): Integer;
var
  P: Integer;
begin
  if Offset < 1 then Offset := 1;
  if Offset > Length(S) then Exit(0);
  P := Pos(SubStr, Copy(S, Offset, MaxInt));
  if P = 0 then Result := 0 else Result := P + Offset - 1;
end;

function UrlEncode(const S: string): string;
const
  Hex: array[0..15] of Char = '0123456789ABCDEF';
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if C in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then
      Result := Result + C
    else
      Result := Result + '%' + Hex[Ord(C) shr 4] + Hex[Ord(C) and 15];
  end;
end;


function CleanDisplayName(const S: string): string;
var
  W, R: UnicodeString;
  I: Integer;
  C: Word;
  LastSpace: Boolean;
begin
  W := UTF8Decode(S);
  R := '';
  LastSpace := False;
  for I := 1 to Length(W) do
  begin
    C := Ord(W[I]);
    if ((C >= $D800) and (C <= $DBFF)) or ((C >= $DC00) and (C <= $DFFF)) or
       ((C >= $2600) and (C <= $27BF)) or ((C >= $2B00) and (C <= $2BFF)) or
       ((C >= $FE00) and (C <= $FE0F)) or (C = $200D) or (C = $20E3) or
       (C = $FEFF) then
      Continue;
    if (C = 32) or (C = 9) or (C = $3000) then
    begin
      if (R <> '') and (not LastSpace) then
      begin
        R := R + ' ';
        LastSpace := True;
      end;
    end
    else
    begin
      R := R + W[I];
      LastSpace := False;
    end;
  end;
  Result := Trim(UTF8Encode(R));
  if Result = '' then Result := Trim(S);
end;

function HtmlEscape(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function FormatBytes(B: Int64): string;
const
  Units: array[0..4] of string = ('B', 'KB', 'MB', 'GB', 'TB');
var
  V: Double;
  I: Integer;
begin
  if B < 0 then B := 0;
  if B < 1024 then
  begin
    Result := IntToStr(B) + ' B';
    Exit;
  end;
  V := B;
  I := 0;
  while (V >= 1024) and (I < High(Units)) do
  begin
    V := V / 1024;
    Inc(I);
  end;
  if V >= 100 then
    Result := Format('%.0f %s', [V, Units[I]])
  else if V >= 10 then
    Result := Format('%.1f %s', [V, Units[I]])
  else
    Result := Format('%.2f %s', [V, Units[I]]);
end;

function FormatSpeed(Bps: Double): string;
const
  Units: array[0..4] of string = ('B/s', 'KB/s', 'MB/s', 'GB/s', 'TB/s');
var
  V: Double;
  I: Integer;
begin
  if Bps < 0 then Bps := 0;
  if Bps < 1 then
  begin
    Result := '0 B/s';
    Exit;
  end;
  V := Bps;
  I := 0;
  while (V >= 1024) and (I < High(Units)) do
  begin
    V := V / 1024;
    Inc(I);
  end;
  if V >= 100 then
    Result := Format('%.0f %s', [V, Units[I]])
  else if V >= 10 then
    Result := Format('%.1f %s', [V, Units[I]])
  else
    Result := Format('%.2f %s', [V, Units[I]]);
end;

function FormatDuration(Sec: Int64): string;
var
  D, H, M, S: Int64;
begin
  if Sec < 0 then Sec := 0;
  D := Sec div 86400;
  Sec := Sec mod 86400;
  H := Sec div 3600;
  M := (Sec mod 3600) div 60;
  S := Sec mod 60;
  if D > 0 then
    Result := Format('%d 天 %02d:%02d:%02d', [D, H, M, S])
  else
    Result := Format('%.2d:%.2d:%.2d', [H, M, S]);
end;

function FormatMinuteSpan(Min: Integer): string;
begin
  if (Min > 0) and (Min mod 1440 = 0) then
    Result := Format('%d 天', [Min div 1440])
  else if (Min >= 60) and (Min mod 60 = 0) then
    Result := Format('%d 小时', [Min div 60])
  else
    Result := Format('%d 分钟', [Min]);
end;

function FormatCount(N: Int64): string;
var
  S: string;
  I: Integer;
begin
  S := IntToStr(N);
  Result := '';
  for I := 1 to Length(S) do
  begin
    if (I > 1) and (((Length(S) - I + 1) mod 3) = 0) then
      Result := Result + ',';
    Result := Result + S[I];
  end;
  if Result = '' then Result := '0';
end;

function NiceCeil(V: Double): Double;
var
  Exp: Double;
  F: Double;
begin
  if V <= 0 then Exit(1024);
  Exp := Power(1024, Floor(LogN(1024, V)));
  F := V / Exp;
  if F <= 1 then Result := Exp
  else if F <= 2 then Result := 2 * Exp
  else if F <= 5 then Result := 5 * Exp
  else if F <= 10 then Result := 10 * Exp
  else if F <= 20 then Result := 20 * Exp
  else if F <= 50 then Result := 50 * Exp
  else if F <= 100 then Result := 100 * Exp
  else Result := 200 * Exp;
end;

function ClampInt(V, Lo, Hi: Integer): Integer;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

function JStr(O: TJSONObject; const Key: string; const Def: string = ''): string;
var
  D: TJSONData;
begin
  Result := Def;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and not (D is TJSONNull) then
  begin
    try
      Result := D.AsString;
    except
      Result := Def;
    end;
  end;
end;

function JInt(O: TJSONObject; const Key: string; Def: Int64 = 0): Int64;
var
  D: TJSONData;
begin
  Result := Def;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and not (D is TJSONNull) then
  begin
    try
      Result := D.AsInt64;
    except
      Result := Def;
    end;
  end;
end;

function JBool(O: TJSONObject; const Key: string; Def: Boolean = False): Boolean;
var
  D: TJSONData;
begin
  Result := Def;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and not (D is TJSONNull) then
  begin
    try
      Result := D.AsBoolean;
    except
      Result := Def;
    end;
  end;
end;

function JObj(O: TJSONObject; const Key: string): TJSONObject;
var
  D: TJSONData;
begin
  Result := nil;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and (D is TJSONObject) then
    Result := TJSONObject(D);
end;

function JArr(O: TJSONObject; const Key: string): TJSONArray;
var
  D: TJSONData;
begin
  Result := nil;
  if O = nil then Exit;
  D := O.Find(Key);
  if (D <> nil) and (D is TJSONArray) then
    Result := TJSONArray(D);
end;

procedure SetCanvasFont(ACanvas: TCanvas; ASize: Integer; ABold: Boolean; AColor: TColor;
  const AFamily: string);
begin
  with ACanvas.Font do
  begin
    Name := AFamily;
    Size := ASize;
    Color := AColor;
    if ABold then
      Style := [fsBold]
    else
      Style := [];
    Quality := fqClearTypeNatural;
  end;
end;

function LoadAppIconHandle(Size: Integer): HICON;
begin
  if Size < 1 then Size := 1;
  Result := LoadImageW(HInstance, 'APPICON', IMAGE_ICON, Size, Size, 0);
end;

procedure DrawAppIconHandle(ACanvas: TCanvas; X, Y, Size: Integer; AIcon: HICON);
begin
  if AIcon <> 0 then
    DrawIconEx(ACanvas.Handle, X, Y, AIcon, Size, Size, 0, 0, 3); // DI_NORMAL
end;

procedure SetIconFont(ACanvas: TCanvas; ASize: Integer; AColor: TColor);
begin
  SetCanvasFont(ACanvas, ASize, False, AColor, ICON_FONT);
end;

function DrawTextEx(ACanvas: TCanvas; X, Y, W, H: Integer; const AText: string;
  AAlign: TAlignment; ALayout: TTextLayout; AEllipsis: Boolean): Boolean;
var
  R: TRect;
  Style: TTextStyle;
begin
  if (W <= 0) or (H <= 0) then Exit(False);
  R.Left := X;
  R.Top := Y;
  R.Right := X + W;
  R.Bottom := Y + H;
  FillChar(Style, SizeOf(Style), 0);
  Style.Alignment := AAlign;
  Style.Layout := ALayout;
  Style.SingleLine := True;
  Style.Clipping := True;
  Style.ShowPrefix := False;
  Style.EndEllipsis := AEllipsis;
  Style.WordBreak := False;
  Style.RightToLeft := False;
  Style.Opaque := False;
  Style.ExpandTabs := False;
  Style.SystemFont := False;
  ACanvas.Brush.Style := bsClear;
  ACanvas.TextRect(R, R.Left, R.Top, AText, Style);
  Result := True;
end;

procedure DrawTextAt(ACanvas: TCanvas; X, Y, W, H: Integer; const AText: string;
  ASize: Integer; ABold: Boolean; AColor: TColor; AAlign: TAlignment;
  const AFamily: string; ALayout: TTextLayout; AEllipsis: Boolean);
begin
  SetCanvasFont(ACanvas, ASize, ABold, AColor, AFamily);
  DrawTextEx(ACanvas, X, Y, W, H, AText, AAlign, ALayout, AEllipsis);
end;

procedure DrawIconAt(ACanvas: TCanvas; X, Y, W, H: Integer; const AGlyph: string;
  ASize: Integer; AColor: TColor; AAlign: TAlignment);
begin
  SetIconFont(ACanvas, ASize, AColor);
  DrawTextEx(ACanvas, X, Y, W, H, AGlyph, AAlign, tlCenter, False);
end;

end.
