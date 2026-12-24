unit ugfx;

{$mode objfpc}{$H+}
{$codepage utf8}

{ Minimal GDI+ helper layer for anti-aliased rounded shapes, gradients and charts.
  Only shapes are drawn through GDI+; text is rendered by LCL's Canvas. }

interface

uses
  Windows, Graphics, Types, SysUtils, Math;

type
  TGpGraphics = Pointer;
  TGpBrush = Pointer;
  TGpPen = Pointer;
  TGpPath = Pointer;

  TGpRect = record
    X, Y, Width, Height: Integer;
  end;
  PGpRect = ^TGpRect;

function GfxStartup: Boolean;
procedure GfxShutdown;
function GfxBegin(ACanvas: TCanvas): TGpGraphics;
procedure GfxEnd(var G: TGpGraphics);
function GfxColor(C: TColor; Alpha: Byte = 255): DWORD; inline;

function FillRoundRect(G: TGpGraphics; X, Y, W, H, R: Integer; Color: TColor; Alpha: Byte = 255): Boolean;
function FillRoundRectGradient(G: TGpGraphics; X, Y, W, H, R: Integer;
  C1, C2: TColor; Alpha1, Alpha2: Byte; ADiagonal: Boolean = False): Boolean;
function DrawRoundRect(G: TGpGraphics; X, Y, W, H, R, LineWidth: Integer;
  Color: TColor; Alpha: Byte = 255): Boolean;
function FillRect(G: TGpGraphics; X, Y, W, H: Integer; Color: TColor; Alpha: Byte = 255): Boolean;
function FillCircle(G: TGpGraphics; CX, CY, R: Integer; Color: TColor; Alpha: Byte = 255): Boolean;
function DrawCircle(G: TGpGraphics; CX, CY, R, LineWidth: Integer; Color: TColor; Alpha: Byte = 255): Boolean;
function DrawArc(G: TGpGraphics; X, Y, W, H, StartAngle, SweepAngle, LineWidth: Integer;
  Color: TColor; Alpha: Byte = 255): Boolean;
function DrawLine(G: TGpGraphics; X1, Y1, X2, Y2, LineWidth: Integer; Color: TColor; Alpha: Byte = 255): Boolean;
function FillPolygon(G: TGpGraphics; const Pts: array of TPoint; Color: TColor; Alpha: Byte = 255): Boolean;
function SetClipRoundRect(G: TGpGraphics; X, Y, W, H, R: Integer): Boolean;
procedure ResetClip(G: TGpGraphics);

implementation

type
  TGdiplusStartupInput = record
    GdiplusVersion: DWORD;
    DebugEventCallback: Pointer;
    SuppressBackgroundThread: BOOL;
    SuppressExternalCodecs: BOOL;
  end;
  PGdiplusStartupInput = ^TGdiplusStartupInput;

var
  GfxToken: NativeUInt = 0;
  GfxReady: Boolean = False;

function GdiplusStartup(out Token: NativeUInt; Input: PGdiplusStartupInput; Output: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdiplusStartup';
procedure GdiplusShutdown(Token: NativeUInt); stdcall;
  external 'gdiplus.dll' name 'GdiplusShutdown';
function GdipCreateFromHDC(DC: HDC; out Graphics: TGpGraphics): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreateFromHDC';
function GdipDeleteGraphics(Graphics: TGpGraphics): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeleteGraphics';
function GdipSetSmoothingMode(Graphics: TGpGraphics; Mode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetSmoothingMode';
function GdipSetPixelOffsetMode(Graphics: TGpGraphics; Mode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetPixelOffsetMode';
function GdipCreateSolidFill(Color: DWORD; out Brush: TGpBrush): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreateSolidFill';
function GdipDeleteBrush(Brush: TGpBrush): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeleteBrush';
function GdipCreateLineBrushFromRectI(Rect: PGpRect; Color1, Color2: DWORD;
  Mode, WrapMode: Integer; out Brush: TGpBrush): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreateLineBrushFromRectI';
function GdipCreatePen1(Color: DWORD; Width: Single; Unit_: Integer; out Pen: TGpPen): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreatePen1';
function GdipDeletePen(Pen: TGpPen): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeletePen';
function GdipCreatePath(BrushMode: Integer; out Path: TGpPath): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreatePath';
function GdipAddPathArc(Path: TGpPath; X, Y, Width, Height, StartAngle, SweepAngle: Single): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipAddPathArc';
function GdipAddPathLine(Path: TGpPath; X1, Y1, X2, Y2: Single): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipAddPathLine';
function GdipClosePathFigure(Path: TGpPath): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipClosePathFigure';
function GdipDeletePath(Path: TGpPath): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeletePath';
function GdipFillPath(Graphics: TGpGraphics; Brush: TGpBrush; Path: TGpPath): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillPath';
function GdipDrawPath(Graphics: TGpGraphics; Pen: TGpPen; Path: TGpPath): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawPath';
function GdipFillEllipseI(Graphics: TGpGraphics; Brush: TGpBrush; X, Y, Width, Height: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillEllipseI';
function GdipDrawEllipseI(Graphics: TGpGraphics; Pen: TGpPen; X, Y, Width, Height: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawEllipseI';
function GdipFillRectangleI(Graphics: TGpGraphics; Brush: TGpBrush; X, Y, Width, Height: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillRectangleI';
function GdipDrawLineI(Graphics: TGpGraphics; Pen: TGpPen; X1, Y1, X2, Y2: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawLineI';
function GdipFillPolygonI(Graphics: TGpGraphics; Brush: TGpBrush; Points: PPoint; Count, FillMode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillPolygonI';
function GdipDrawArcI(Graphics: TGpGraphics; Pen: TGpPen; X, Y, Width, Height, StartAngle, SweepAngle: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawArcI';
function GdipSetClipPath(Graphics: TGpGraphics; Path: TGpPath; CombineMode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetClipPath';
function GdipResetClip(Graphics: TGpGraphics): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipResetClip';

function GfxStartup: Boolean;
var
  Input: TGdiplusStartupInput;
begin
  if GfxReady then Exit(True);
  FillChar(Input, SizeOf(Input), 0);
  Input.GdiplusVersion := 1;
  try
    Result := GdiplusStartup(GfxToken, @Input, nil) = 0;
  except
    Result := False;
  end;
  GfxReady := Result;
end;

procedure GfxShutdown;
begin
  if GfxReady then
  begin
    GdiplusShutdown(GfxToken);
    GfxReady := False;
    GfxToken := 0;
  end;
end;

function GfxBegin(ACanvas: TCanvas): TGpGraphics;
begin
  Result := nil;
  if not GfxReady then Exit;
  if GdipCreateFromHDC(ACanvas.Handle, Result) <> 0 then
  begin
    Result := nil;
    Exit;
  end;
  GdipSetSmoothingMode(Result, 4);   // SmoothingModeAntiAlias
  GdipSetPixelOffsetMode(Result, 2); // PixelOffsetModeHighQuality
end;

procedure GfxEnd(var G: TGpGraphics);
begin
  if G <> nil then
  begin
    GdipDeleteGraphics(G);
    G := nil;
  end;
end;

function GfxColor(C: TColor; Alpha: Byte): DWORD; inline;
var
  V: DWORD;
begin
  V := DWORD(C);
  Result := (DWORD(Alpha) shl 24) or ((V and $FF) shl 16) or (V and $FF00) or ((V shr 16) and $FF);
end;

function MakeRoundPath(X, Y, W, H, R: Integer): TGpPath;
var
  D: Single;
begin
  Result := nil;
  if (W <= 0) or (H <= 0) then Exit;
  if R < 0 then R := 0;
  if R * 2 > W then R := W div 2;
  if R * 2 > H then R := H div 2;
  if GdipCreatePath(0, Result) <> 0 then
  begin
    Result := nil;
    Exit;
  end;
  if R <= 0 then
  begin
    GdipAddPathLine(Result, X, Y, X + W, Y);
    GdipAddPathLine(Result, X + W, Y, X + W, Y + H);
    GdipAddPathLine(Result, X + W, Y + H, X, Y + H);
    GdipAddPathLine(Result, X, Y + H, X, Y);
    GdipClosePathFigure(Result);
  end
  else
  begin
    D := R * 2.0;
    GdipAddPathArc(Result, X, Y, D, D, 180, 90);
    GdipAddPathArc(Result, X + W - D, Y, D, D, 270, 90);
    GdipAddPathArc(Result, X + W - D, Y + H - D, D, D, 0, 90);
    GdipAddPathArc(Result, X, Y + H - D, D, D, 90, 90);
    GdipClosePathFigure(Result);
  end;
end;

function FillRoundRect(G: TGpGraphics; X, Y, W, H, R: Integer; Color: TColor; Alpha: Byte): Boolean;
var
  Path: TGpPath;
  Brush: TGpBrush;
begin
  Result := False;
  if G = nil then Exit;
  Path := MakeRoundPath(X, Y, W, H, R);
  if Path = nil then Exit;
  try
    if GdipCreateSolidFill(GfxColor(Color, Alpha), Brush) = 0 then
    begin
      try
        Result := GdipFillPath(G, Brush, Path) = 0;
      finally
        GdipDeleteBrush(Brush);
      end;
    end;
  finally
    GdipDeletePath(Path);
  end;
end;

function FillRoundRectGradient(G: TGpGraphics; X, Y, W, H, R: Integer;
  C1, C2: TColor; Alpha1, Alpha2: Byte; ADiagonal: Boolean): Boolean;
var
  Path: TGpPath;
  Brush: TGpBrush;
  GR: TGpRect;
  Mode: Integer;
begin
  Result := False;
  if G = nil then Exit;
  Path := MakeRoundPath(X, Y, W, H, R);
  if Path = nil then Exit;
  try
    GR.X := X;
    GR.Y := Y;
    GR.Width := W;
    GR.Height := H;
    if ADiagonal then Mode := 2 else Mode := 1; // ForwardDiagonal / Vertical
    if GdipCreateLineBrushFromRectI(@GR, GfxColor(C1, Alpha1), GfxColor(C2, Alpha2), Mode, 0, Brush) = 0 then
    begin
      try
        Result := GdipFillPath(G, Brush, Path) = 0;
      finally
        GdipDeleteBrush(Brush);
      end;
    end;
  finally
    GdipDeletePath(Path);
  end;
end;

function DrawRoundRect(G: TGpGraphics; X, Y, W, H, R, LineWidth: Integer;
  Color: TColor; Alpha: Byte): Boolean;
var
  Path: TGpPath;
  Pen: TGpPen;
begin
  Result := False;
  if G = nil then Exit;
  Path := MakeRoundPath(X, Y, W, H, R);
  if Path = nil then Exit;
  try
    if GdipCreatePen1(GfxColor(Color, Alpha), LineWidth, 2, Pen) = 0 then
    begin
      try
        Result := GdipDrawPath(G, Pen, Path) = 0;
      finally
        GdipDeletePen(Pen);
      end;
    end;
  finally
    GdipDeletePath(Path);
  end;
end;

function FillRect(G: TGpGraphics; X, Y, W, H: Integer; Color: TColor; Alpha: Byte): Boolean;
var
  Brush: TGpBrush;
begin
  Result := False;
  if G = nil then Exit;
  if GdipCreateSolidFill(GfxColor(Color, Alpha), Brush) = 0 then
  begin
    try
      Result := GdipFillRectangleI(G, Brush, X, Y, W, H) = 0;
    finally
      GdipDeleteBrush(Brush);
    end;
  end;
end;

function FillCircle(G: TGpGraphics; CX, CY, R: Integer; Color: TColor; Alpha: Byte): Boolean;
var
  Brush: TGpBrush;
begin
  Result := False;
  if G = nil then Exit;
  if R <= 0 then Exit;
  if GdipCreateSolidFill(GfxColor(Color, Alpha), Brush) = 0 then
  begin
    try
      Result := GdipFillEllipseI(G, Brush, CX - R, CY - R, R * 2, R * 2) = 0;
    finally
      GdipDeleteBrush(Brush);
    end;
  end;
end;

function DrawCircle(G: TGpGraphics; CX, CY, R, LineWidth: Integer; Color: TColor; Alpha: Byte): Boolean;
var
  Pen: TGpPen;
begin
  Result := False;
  if G = nil then Exit;
  if R <= 0 then Exit;
  if GdipCreatePen1(GfxColor(Color, Alpha), LineWidth, 2, Pen) = 0 then
  begin
    try
      Result := GdipDrawEllipseI(G, Pen, CX - R, CY - R, R * 2, R * 2) = 0;
    finally
      GdipDeletePen(Pen);
    end;
  end;
end;

function DrawArc(G: TGpGraphics; X, Y, W, H, StartAngle, SweepAngle, LineWidth: Integer;
  Color: TColor; Alpha: Byte): Boolean;
var
  Pen: TGpPen;
begin
  Result := False;
  if G = nil then Exit;
  if GdipCreatePen1(GfxColor(Color, Alpha), LineWidth, 2, Pen) = 0 then
  begin
    try
      Result := GdipDrawArcI(G, Pen, X, Y, W, H, StartAngle, SweepAngle) = 0;
    finally
      GdipDeletePen(Pen);
    end;
  end;
end;

function DrawLine(G: TGpGraphics; X1, Y1, X2, Y2, LineWidth: Integer; Color: TColor; Alpha: Byte): Boolean;
var
  Pen: TGpPen;
begin
  Result := False;
  if G = nil then Exit;
  if GdipCreatePen1(GfxColor(Color, Alpha), LineWidth, 2, Pen) = 0 then
  begin
    try
      Result := GdipDrawLineI(G, Pen, X1, Y1, X2, Y2) = 0;
    finally
      GdipDeletePen(Pen);
    end;
  end;
end;

function FillPolygon(G: TGpGraphics; const Pts: array of TPoint; Color: TColor; Alpha: Byte): Boolean;
var
  Brush: TGpBrush;
begin
  Result := False;
  if G = nil then Exit;
  if Length(Pts) < 3 then Exit;
  if GdipCreateSolidFill(GfxColor(Color, Alpha), Brush) = 0 then
  begin
    try
      Result := GdipFillPolygonI(G, Brush, @Pts[0], Length(Pts), 0) = 0;
    finally
      GdipDeleteBrush(Brush);
    end;
  end;
end;


function SetClipRoundRect(G: TGpGraphics; X, Y, W, H, R: Integer): Boolean;
var
  Path: TGpPath;
begin
  Result := False;
  if G = nil then Exit;
  Path := MakeRoundPath(X, Y, W, H, R);
  if Path = nil then Exit;
  try
    Result := GdipSetClipPath(G, Path, 1) = 0; // CombineModeIntersect
  finally
    GdipDeletePath(Path);
  end;
end;

procedure ResetClip(G: TGpGraphics);
begin
  if G <> nil then
    GdipResetClip(G);
end;

end.
