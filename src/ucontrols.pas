unit ucontrols;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx, umodel;

type
  TFlatButtonStyle = (bsPrimary, bsSecondary, bsGhost, bsDanger, bsSuccess, bsSoftAccent);

  TFlatButton = class(TGraphicControl)
  private
    FCaption: string;
    FGlyph: string;
    FStyle: TFlatButtonStyle;
    FFontSize: Integer;
    FHover: Boolean;
    FDown: Boolean;
    procedure SetCaption(const Value: string);
    procedure SetGlyph(const Value: string);
    procedure SetStyle(Value: TFlatButtonStyle);
    procedure SetFontSize(Value: Integer);
  protected
    procedure Paint; override;
    procedure Click; override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    property Caption: string read FCaption write SetCaption;
    property Glyph: string read FGlyph write SetGlyph;
    property Style: TFlatButtonStyle read FStyle write SetStyle;
    property FontSize: Integer read FFontSize write SetFontSize;
  end;

  TToggleSwitch = class(TGraphicControl)
  private
    FChecked: Boolean;
    FHover: Boolean;
    FOnChange: TNotifyEvent;
    procedure SetChecked(Value: Boolean);
  protected
    procedure Paint; override;
    procedure Click; override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Checked: Boolean read FChecked write SetChecked;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

  TToastPanel = class(TCustomControl)
  private
    FText: string;
    FKind: TLogKind;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowToast(const AText: string; AKind: TLogKind = lkInfo);
  end;

  { Floating non-modal task progress card with a Cancel button. }
  TTaskPanel = class(TCustomControl)
  private
    FTitle: string;
    FDetail: string;
    FElapsedSec: Integer;
    FPulse: Integer;
    FCancelling: Boolean;
    FHoverCancel: Boolean;
    FCancelRect: TRect;
    FOnCancel: TNotifyEvent;
    procedure Reposition;
    function IsOnCancel(X, Y: Integer): Boolean;
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure Click; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowTask(const ATitle, ADetail: string);
    procedure UpdateTask(const ADetail: string; AElapsedSec: Integer; ACancelling: Boolean);
    procedure HideTask;
    procedure Tick;
    property Cancelling: Boolean read FCancelling;
    property OnCancel: TNotifyEvent read FOnCancel write FOnCancel;
  end;

  { Rounded card surface used on the settings page as a native container background. }
  TFlatCard = class(TCustomControl)
  private
    FRadius: Integer;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Radius: Integer read FRadius write FRadius;
  end;

implementation

{ ---------------- TFlatButton ---------------- }

constructor TFlatButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCaption := '';
  FGlyph := '';
  FStyle := bsSecondary;
  FFontSize := 10;
  FHover := False;
  FDown := False;
  Cursor := crHandPoint;
  Width := DIP(96);
  Height := DIP(36);
  ControlStyle := ControlStyle + [csOpaque];
end;

procedure TFlatButton.SetCaption(const Value: string);
begin
  if FCaption <> Value then
  begin
    FCaption := Value;
    Invalidate;
  end;
end;

procedure TFlatButton.SetGlyph(const Value: string);
begin
  if FGlyph <> Value then
  begin
    FGlyph := Value;
    Invalidate;
  end;
end;

procedure TFlatButton.SetStyle(Value: TFlatButtonStyle);
begin
  if FStyle <> Value then
  begin
    FStyle := Value;
    Invalidate;
  end;
end;

procedure TFlatButton.SetFontSize(Value: Integer);
begin
  if FFontSize <> Value then
  begin
    FFontSize := Value;
    Invalidate;
  end;
end;

procedure TFlatButton.Click;
begin
  inherited Click;
  Invalidate;
end;

procedure TFlatButton.MouseEnter;
begin
  inherited MouseEnter;
  FHover := True;
  Invalidate;
end;

procedure TFlatButton.MouseLeave;
begin
  inherited MouseLeave;
  FHover := False;
  FDown := False;
  Invalidate;
end;

procedure TFlatButton.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FDown := True;
    Invalidate;
  end;
end;

procedure TFlatButton.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  FDown := False;
  Invalidate;
end;

procedure TFlatButton.Paint;
var
  G: TGpGraphics;
  Bg, Fg, Border: TColor;
  HasBorder: Boolean;
  R: TRect;
  R2: TRect;
  TX, TY, TW, TH, IX, IW, Gap, TotalW, TextW, IconW: Integer;
  GlyphSize: Integer;
begin
  if Parent = nil then Exit;
  Canvas.Brush.Color := Parent.Color;
  Canvas.FillRect(ClientRect);
  Canvas.Brush.Style := bsClear;

  Bg := COL_SURFACE2;
  Fg := COL_TEXT;
  Border := COL_BORDER;
  HasBorder := False;

  if not Enabled then
  begin
    if FStyle = bsGhost then
    begin
      Bg := Parent.Color;
      HasBorder := False;
    end
    else if FStyle = bsPrimary then
    begin
      Bg := COL_ACCENT_SOFT;
      HasBorder := False;
    end
    else
    begin
      Bg := COL_SURFACE;
      HasBorder := True;
      Border := COL_BORDER_SOFT;
    end;
    Fg := COL_MUTED;
  end
  else
  begin
    case FStyle of
      bsPrimary:
        begin
          Bg := COL_ACCENT;
          if FHover then Bg := COL_ACCENT_HOVER;
          if FDown then Bg := COL_ACCENT;
          Fg := COL_WHITE;
        end;
      bsSecondary:
        begin
          Bg := COL_SURFACE2;
          if FHover then Bg := COL_CARD_HOVER;
          if FDown then Bg := COL_BORDER;
          Fg := COL_TEXT;
          HasBorder := True;
          Border := COL_BORDER;
        end;
      bsGhost:
        begin
          Bg := Parent.Color;
          if FHover then Bg := COL_NAV_HOVER;
          Fg := COL_SUBTEXT;
          if FHover then Fg := COL_TEXT;
        end;
      bsDanger:
        begin
          Bg := COL_RED_SOFT;
          Fg := COL_RED;
          if FHover then
          begin
            Bg := COL_RED;
            Fg := COL_WHITE;
          end;
        end;
      bsSuccess:
        begin
          Bg := COL_GREEN_SOFT;
          Fg := COL_GREEN;
          if FHover then Bg := COL_GREEN;
          if FHover then Fg := COL_BG_DEEP;
        end;
      bsSoftAccent:
        begin
          Bg := COL_ACCENT_SOFT;
          Fg := COL_ACCENT_TEXT;
          if FHover then Bg := COL_NAV_ACTIVE;
        end;
    end;
  end;

  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, 0, 0, Width, Height, DIP(9), Bg);
    if HasBorder then
      DrawRoundRect(G, 0, 0, Width - 1, Height - 1, DIP(9), 1, Border);
    GfxEnd(G);
  end;

  SetCanvasFont(Canvas, FFontSize, True, Fg);
  TextW := Canvas.TextWidth(FCaption);
  GlyphSize := FFontSize;
  SetIconFont(Canvas, GlyphSize, Fg);
  if FGlyph <> '' then IconW := Canvas.TextWidth(FGlyph) else IconW := 0;

  Gap := 0;
  if (FGlyph <> '') and (FCaption <> '') then Gap := DIP(7);
  TotalW := IconW + Gap + TextW;
  IX := (Width - TotalW) div 2;
  R.Left := 0;
  R.Top := 0;
  R.Right := Width;
  R.Bottom := Height;

  if (FGlyph <> '') and (FCaption <> '') then
  begin
    SetIconFont(Canvas, GlyphSize, Fg);
    R2 := R;
    R2.Left := IX;
    R2.Right := IX + IconW + DIP(3);
    DrawTextEx(Canvas, R2.Left, 0, R2.Right - R2.Left, Height, FGlyph, taCenter, tlCenter, False);
    SetCanvasFont(Canvas, FFontSize, True, Fg);
    DrawTextEx(Canvas, IX + IconW + Gap, 0, TextW + DIP(2), Height, FCaption, taLeftJustify, tlCenter, False);
  end
  else if FGlyph <> '' then
  begin
    SetIconFont(Canvas, GlyphSize, Fg);
    DrawTextEx(Canvas, 0, 0, Width, Height, FGlyph, taCenter, tlCenter, False);
  end
  else
  begin
    SetCanvasFont(Canvas, FFontSize, True, Fg);
    DrawTextEx(Canvas, 0, 0, Width, Height, FCaption, taCenter, tlCenter, True);
  end;
end;

{ ---------------- TToggleSwitch ---------------- }

constructor TToggleSwitch.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FChecked := False;
  FHover := False;
  Cursor := crHandPoint;
  Width := DIP(46);
  Height := DIP(26);
  ControlStyle := ControlStyle + [csOpaque];
end;

procedure TToggleSwitch.SetChecked(Value: Boolean);
begin
  if FChecked <> Value then
  begin
    FChecked := Value;
    Invalidate;
  end;
end;

procedure TToggleSwitch.Click;
begin
  if Enabled then
  begin
    FChecked := not FChecked;
    Invalidate;
    if Assigned(FOnChange) then FOnChange(Self);
  end;
end;

procedure TToggleSwitch.MouseEnter;
begin
  inherited MouseEnter;
  FHover := True;
  Invalidate;
end;

procedure TToggleSwitch.MouseLeave;
begin
  inherited MouseLeave;
  FHover := False;
  Invalidate;
end;

procedure TToggleSwitch.Paint;
var
  G: TGpGraphics;
  Track, Knob: TColor;
  KnobR, CX, CY: Integer;
begin
  if Parent = nil then Exit;
  Canvas.Brush.Color := Parent.Color;
  Canvas.FillRect(ClientRect);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    if FChecked then
    begin
      if FHover then Track := COL_ACCENT_HOVER else Track := COL_ACCENT;
    end
    else
    begin
      if FHover then Track := COL_BORDER else Track := COL_SURFACE2;
    end;
    if not Enabled then
      Track := COL_SURFACE2;
    FillRoundRect(G, 0, 0, Width, Height, Height div 2, Track);
    if not FChecked and Enabled then
      DrawRoundRect(G, 0, 0, Width - 1, Height - 1, Height div 2, 1, COL_BORDER);
    Knob := COL_WHITE;
    if not Enabled then Knob := COL_MUTED;
    KnobR := Height div 2 - DIP(3);
    CY := Height div 2;
    if FChecked then CX := Width - Height div 2 else CX := Height div 2;
    FillCircle(G, CX, CY, KnobR, Knob);
    GfxEnd(G);
  end;
end;

{ ---------------- TToastPanel ---------------- }

constructor TToastPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Visible := False;
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
  Width := DIP(260);
  Height := DIP(48);
  FKind := lkInfo;
end;

procedure TToastPanel.ShowToast(const AText: string; AKind: TLogKind);
var
  W: Integer;
begin
  FText := AText;
  FKind := AKind;
  Canvas.Font.Name := UiFontName;
  Canvas.Font.Size := 10;
  Canvas.Font.Style := [];
  W := Canvas.TextWidth(AText) + DIP(84);
  if W > DIP(640) then W := DIP(640);
  if W < DIP(200) then W := DIP(200);
  Width := W;
  Height := DIP(48);
  if Parent <> nil then
    Left := (Parent.ClientWidth - Width) div 2;
  Top := DIP(96);
  Visible := True;
  BringToFront;
  Invalidate;
end;

procedure TToastPanel.Paint;
var
  G: TGpGraphics;
  Accent, Soft: TColor;
  Glyph: string;
  X: Integer;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  case FKind of
    lkSuccess:
      begin
        Accent := COL_GREEN;
        Soft := COL_GREEN_SOFT;
        Glyph := GLYPH_CHECK_CIRCLE;
      end;
    lkWarn:
      begin
        Accent := COL_AMBER;
        Soft := COL_AMBER_SOFT;
        Glyph := GLYPH_WARNING;
      end;
    lkError:
      begin
        Accent := COL_RED;
        Soft := COL_RED_SOFT;
        Glyph := GLYPH_ERROR;
      end;
  else
    begin
      Accent := COL_ACCENT;
      Soft := COL_ACCENT_SOFT;
      Glyph := GLYPH_INFO;
    end;
  end;

  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, 0, 0, Width, Height, DIP(12), COL_SURFACE_HI, 246);
    DrawRoundRect(G, 0, 0, Width - 1, Height - 1, DIP(12), 1, Accent, 150);
    FillCircle(G, DIP(25), Height div 2, DIP(13), Soft);
    GfxEnd(G);
  end;
  X := DIP(12);
  DrawIconAt(Canvas, X, 0, DIP(26), Height, Glyph, 11, Accent);
  DrawTextAt(Canvas, DIP(46), 0, Width - DIP(60), Height, FText, 10, False, COL_TEXT,
    taLeftJustify, UiFontName, tlCenter, True);
end;


{ ---------------- TTaskPanel ---------------- }

constructor TTaskPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Visible := False;
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
  Width := DIP(392);
  Height := DIP(100);
  FPulse := 0;
  FCancelling := False;
  FHoverCancel := False;
  FElapsedSec := 0;
  FCancelRect.Left := 0;
  FCancelRect.Top := 0;
  FCancelRect.Right := 0;
  FCancelRect.Bottom := 0;
end;

function TTaskPanel.IsOnCancel(X, Y: Integer): Boolean;
begin
  Result := Types.PtInRect(FCancelRect, Types.Point(X, Y));
end;

procedure TTaskPanel.Reposition;
var
  NL, NT: Integer;
begin
  if Parent = nil then Exit;
  NL := Parent.ClientWidth - Width - DIP(24);
  NT := Parent.ClientHeight - Height - DIP(24);
  if NL < DIP(8) then NL := DIP(8);
  if NT < DIP(8) then NT := DIP(8);
  if (Left <> NL) or (Top <> NT) then
    SetBounds(NL, NT, Width, Height);
end;

procedure TTaskPanel.ShowTask(const ATitle, ADetail: string);
begin
  FTitle := ATitle;
  FDetail := ADetail;
  FElapsedSec := 0;
  FPulse := 0;
  FCancelling := False;
  FHoverCancel := False;
  Cursor := crDefault;
  Visible := True;
  BringToFront;
  Reposition;
  Invalidate;
end;

procedure TTaskPanel.UpdateTask(const ADetail: string; AElapsedSec: Integer; ACancelling: Boolean);
var
  NeedRepaint: Boolean;
begin
  if not Visible then Exit;
  NeedRepaint := (FDetail <> ADetail) or (FElapsedSec <> AElapsedSec) or (FCancelling <> ACancelling);
  FDetail := ADetail;
  FElapsedSec := AElapsedSec;
  FCancelling := ACancelling;
  if FCancelling then FHoverCancel := False;
  Reposition;
  if NeedRepaint then Invalidate;
end;

procedure TTaskPanel.HideTask;
begin
  Visible := False;
  FHoverCancel := False;
  Cursor := crDefault;
end;

procedure TTaskPanel.Tick;
begin
  if not Visible then Exit;
  FPulse := (FPulse + 5) mod 200;
  Reposition;
  Invalidate;
end;

procedure TTaskPanel.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  H: Boolean;
begin
  inherited MouseMove(Shift, X, Y);
  H := IsOnCancel(X, Y) and not FCancelling;
  if H <> FHoverCancel then
  begin
    FHoverCancel := H;
    if H then Cursor := crHandPoint else Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TTaskPanel.MouseLeave;
begin
  inherited MouseLeave;
  if FHoverCancel then
  begin
    FHoverCancel := False;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TTaskPanel.Click;
var
  P: TPoint;
  X, Y: Integer;
begin
  P := ClientToScreen(Types.Point(0, 0));
  X := Mouse.CursorPos.X - P.X;
  Y := Mouse.CursorPos.Y - P.Y;
  if (not FCancelling) and IsOnCancel(X, Y) then
  begin
    FCancelling := True;
    FHoverCancel := False;
    Cursor := crDefault;
    Invalidate;
    if Assigned(FOnCancel) then FOnCancel(Self);
  end;
end;

procedure TTaskPanel.Paint;
var
  G: TGpGraphics;
  Bg, Fg, Border, ThumbCol: TColor;
  TrackX, TrackY, TrackW, TrackH, ThumbW, ThumbX, Pos: Integer;
  ElapsedTxt, Cap: string;
begin
  if Parent = nil then Exit;
  Canvas.Brush.Color := Parent.Color;
  Canvas.FillRect(ClientRect);

  FCancelRect.Right := Width - DIP(16);
  FCancelRect.Left := FCancelRect.Right - DIP(66);
  FCancelRect.Bottom := Height - DIP(14);
  FCancelRect.Top := FCancelRect.Bottom - DIP(26);

  if FCancelling then Border := COL_BORDER else Border := COL_ACCENT;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRectGradient(G, 0, 0, Width, Height, DIP(14), COL_SURFACE_HI, COL_SURFACE, 252, 252, True);
    DrawRoundRect(G, 0, 0, Width - 1, Height - 1, DIP(14), 1, Border, 150);
    GfxEnd(G);
  end;

  // title + elapsed
  DrawTextAt(Canvas, DIP(18), DIP(11), Width - DIP(92), DIP(24), FTitle, 10, True, COL_TEXT);
  ElapsedTxt := IntToStr(FElapsedSec) + 's';
  DrawTextAt(Canvas, Width - DIP(74), DIP(11), DIP(56), DIP(24), ElapsedTxt, 8, False, COL_MUTED, taRightJustify);

  // detail
  DrawTextAt(Canvas, DIP(18), DIP(36), Width - DIP(36), DIP(22), FDetail, 9, False, COL_SUBTEXT);

  // cancel pill
  if FCancelling then
  begin
    Bg := COL_SURFACE2;
    Fg := COL_MUTED;
    Cap := '取消中';
  end
  else if FHoverCancel then
  begin
    Bg := COL_RED_SOFT;
    Fg := COL_RED;
    Cap := '取消';
  end
  else
  begin
    Bg := COL_SURFACE2;
    Fg := COL_SUBTEXT;
    Cap := '取消';
  end;
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, FCancelRect.Left, FCancelRect.Top, FCancelRect.Right - FCancelRect.Left,
      FCancelRect.Bottom - FCancelRect.Top, DIP(9), Bg);
    if not FCancelling then
      DrawRoundRect(G, FCancelRect.Left, FCancelRect.Top, (FCancelRect.Right - FCancelRect.Left) - 1,
        (FCancelRect.Bottom - FCancelRect.Top) - 1, DIP(9), 1, COL_BORDER);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, FCancelRect.Left, FCancelRect.Top, FCancelRect.Right - FCancelRect.Left,
    FCancelRect.Bottom - FCancelRect.Top, Cap, 9, True, Fg, taCenter);

  // progress track
  TrackX := DIP(18);
  TrackY := Height - DIP(22);
  TrackW := FCancelRect.Left - DIP(14) - TrackX;
  TrackH := DIP(5);
  if TrackW > DIP(20) then
  begin
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillRoundRect(G, TrackX, TrackY, TrackW, TrackH, TrackH div 2, COL_INPUT);
      ThumbW := Round(TrackW * 0.32);
      if ThumbW < DIP(24) then ThumbW := DIP(24);
      if FCancelling then
      begin
        ThumbCol := COL_MUTED;
        ThumbX := TrackX;
        ThumbW := Round(TrackW * 0.18);
      end
      else
      begin
        ThumbCol := COL_ACCENT;
        if FPulse > 100 then Pos := 200 - FPulse else Pos := FPulse;
        ThumbX := TrackX + Round((TrackW - ThumbW) * Pos / 100.0);
      end;
      FillRoundRect(G, ThumbX, TrackY, ThumbW, TrackH, TrackH div 2, ThumbCol);
      GfxEnd(G);
    end;
  end;
end;

{ ---------------- TFlatCard ---------------- }

constructor TFlatCard.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRadius := DIP(16);
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csOpaque];
end;

procedure TFlatCard.Paint;
var
  G: TGpGraphics;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, 0, 0, Width, Height, FRadius, COL_SURFACE);
    DrawRoundRect(G, 0, 0, Width - 1, Height - 1, FRadius, 1, COL_BORDER_SOFT);
    GfxEnd(G);
  end;
end;

end.
