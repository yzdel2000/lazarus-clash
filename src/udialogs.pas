unit udialogs;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Dialogs,
  Types, Windows, Math, LCLType,
  uutil, ugfx, umodel, ucontrols;

type
  TMsgDialog = class(TForm)
  private
    FTitle: string;
    FMsg: string;
    FKind: TLogKind;
    FConfirmMode: Boolean;
    FConfirmCaption: string;
    FCancelCaption: string;
    FConfirmDanger: Boolean;
    FBtnOk: TFlatButton;
    FBtnCancel: TFlatButton;
    FMsgHeight: Integer;
    FContentBottom: Integer;
    procedure BtnOkClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  protected
    procedure Paint; override;
  public
    constructor CreateDialog(AOwner: TComponent; const ATitle, AMsg: string; AKind: TLogKind;
      AConfirmMode: Boolean; const AConfirmCaption, ACancelCaption: string; ADanger: Boolean);
  end;

  TUrlImportDialog = class(TForm)
  private
    FUrlEdit: TEdit;
    FNameEdit: TEdit;
    FEnableSwitch: TToggleSwitch;
    FBtnOk: TFlatButton;
    FBtnCancel: TFlatButton;
    FError: string;
    procedure BtnOkClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  protected
    procedure Paint; override;
  public
    constructor CreateDialog(AOwner: TComponent);
    function GetUrl: string;
    function GetName: string;
    function GetActivate: Boolean;
    property Url: string read GetUrl;
    property ProfileName: string read GetName;
    property Activate: Boolean read GetActivate;
  end;

  TProfileEditorDialog = class(TForm)
  private
    FMemo: TMemo;
    FBtnSave: TFlatButton;
    FBtnCancel: TFlatButton;
    FProfileName: string;
    procedure BtnSaveClick(Sender: TObject);
    procedure BtnCancelClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormResized(Sender: TObject);
  protected
    procedure Paint; override;
  public
    constructor CreateDialog(AOwner: TComponent; const AName, AYAML: string);
    function GetYAML: string;
  end;

function MeasureWrappedHeight(ACanvas: TCanvas; const AText: string; AWidth: Integer;
  ASize: Integer; ABold: Boolean): Integer;

function MsgDlg(AOwner: TComponent; const ATitle, AMsg: string; AKind: TLogKind = lkInfo): Integer;
function ConfirmDlg(AOwner: TComponent; const ATitle, AMsg, AConfirmCaption,
  ACancelCaption: string; ADanger: Boolean = False): Boolean;
function UrlImportDlg(AOwner: TComponent; out Url, Name: string; out Activate: Boolean): Boolean;
function ProfileEditorDlg(AOwner: TComponent; const AName, AYAML: string; out NewYAML: string): Boolean;

implementation

function MeasureWrappedHeight(ACanvas: TCanvas; const AText: string; AWidth: Integer;
  ASize: Integer; ABold: Boolean): Integer;
var
  W: WideString;
  R: TRect;
begin
  SetCanvasFont(ACanvas, ASize, ABold, COL_TEXT);
  W := UTF8Decode(AText);
  R.Left := 0;
  R.Top := 0;
  R.Right := AWidth;
  R.Bottom := 0;
  DrawTextW(ACanvas.Handle, PWideChar(W), Length(W), R, DT_CALCRECT or DT_WORDBREAK or
    DT_NOPREFIX or DT_EDITCONTROL);
  Result := R.Bottom - R.Top;
  if Result < ACanvas.TextHeight('Ag') then
    Result := ACanvas.TextHeight('Ag');
end;

procedure DrawWrapped(ACanvas: TCanvas; X, Y, W, H: Integer; const AText: string; AAlign: TAlignment);
var
  Style: TTextStyle;
  R: TRect;
begin
  R.Left := X;
  R.Top := Y;
  R.Right := X + W;
  R.Bottom := Y + H;
  FillChar(Style, SizeOf(Style), 0);
  Style.Alignment := AAlign;
  Style.Layout := tlTop;
  Style.SingleLine := False;
  Style.WordBreak := True;
  Style.Clipping := True;
  Style.ShowPrefix := False;
  Style.EndEllipsis := False;
  Style.Opaque := False;
  Style.RightToLeft := False;
  ACanvas.Brush.Style := bsClear;
  ACanvas.TextRect(R, X, Y, AText, Style);
end;

function KindAccent(AKind: TLogKind): TColor;
begin
  case AKind of
    lkSuccess: Result := COL_GREEN;
    lkWarn: Result := COL_AMBER;
    lkError: Result := COL_RED;
  else
    Result := COL_ACCENT;
  end;
end;

function KindSoft(AKind: TLogKind): TColor;
begin
  case AKind of
    lkSuccess: Result := COL_GREEN_SOFT;
    lkWarn: Result := COL_AMBER_SOFT;
    lkError: Result := COL_RED_SOFT;
  else
    Result := COL_ACCENT_SOFT;
  end;
end;

function KindGlyph(AKind: TLogKind): string;
begin
  case AKind of
    lkSuccess: Result := GLYPH_CHECK_CIRCLE;
    lkWarn: Result := GLYPH_WARNING;
    lkError: Result := GLYPH_ERROR;
  else
    Result := GLYPH_INFO;
  end;
end;

{ ---------------- TMsgDialog ---------------- }

constructor TMsgDialog.CreateDialog(AOwner: TComponent; const ATitle, AMsg: string; AKind: TLogKind;
  AConfirmMode: Boolean; const AConfirmCaption, ACancelCaption: string; ADanger: Boolean);
var
  ContentW, MsgW, MsgH, BtnY, TotalH, BW, MaxH: Integer;
begin
  inherited CreateNew(AOwner);
  FTitle := ATitle;
  FMsg := AMsg;
  FKind := AKind;
  FConfirmMode := AConfirmMode;
  FConfirmCaption := AConfirmCaption;
  FCancelCaption := ACancelCaption;
  FConfirmDanger := ADanger;

  Scaled := False;
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  Color := COL_BG;
  Font.Name := UiFontName;
  Font.Size := 10;
  Caption := ATitle;
  BorderIcons := [biSystemMenu];
  KeyPreview := True;
  DoubleBuffered := True;

  ContentW := DIP(480);
  MsgW := ContentW - DIP(104);
  Canvas.Font.Name := UiFontName;
  MsgH := MeasureWrappedHeight(Canvas, AMsg, MsgW, 10, False);
  MaxH := DIP(360);
  if MsgH > MaxH then MsgH := MaxH;
  FMsgHeight := MsgH + DIP(6);

  BtnY := DIP(26) + DIP(34) + FMsgHeight + DIP(22);
  FContentBottom := BtnY + DIP(40) + DIP(24);
  ClientWidth := ContentW;
  ClientHeight := FContentBottom;

  BW := DIP(104);
  FBtnOk := TFlatButton.Create(Self);
  FBtnOk.Parent := Self;
  FBtnOk.Width := BW;
  FBtnOk.Height := DIP(38);
  FBtnOk.Caption := FConfirmCaption;
  FBtnOk.Glyph := '';
  if FConfirmDanger then FBtnOk.Style := bsDanger else FBtnOk.Style := bsPrimary;
  FBtnOk.Left := ClientWidth - DIP(26) - BW;
  FBtnOk.Top := BtnY;
  FBtnOk.OnClick := @BtnOkClick;

  if FConfirmMode then
  begin
    FBtnCancel := TFlatButton.Create(Self);
    FBtnCancel.Parent := Self;
    FBtnCancel.Width := BW;
    FBtnCancel.Height := DIP(38);
    FBtnCancel.Caption := FCancelCaption;
    FBtnCancel.Style := bsSecondary;
    FBtnCancel.Left := FBtnOk.Left - DIP(12) - BW;
    FBtnCancel.Top := BtnY;
    FBtnCancel.OnClick := @BtnCancelClick;
  end
  else
    FBtnCancel := nil;

  OnKeyDown := @FormKeyDown;
end;

procedure TMsgDialog.BtnOkClick(Sender: TObject);
begin
  ModalResult := mrOk;
end;

procedure TMsgDialog.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TMsgDialog.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    if FConfirmMode then ModalResult := mrCancel else ModalResult := mrOk;
    Key := 0;
  end
  else if (Key = VK_RETURN) and not (ssShift in Shift) then
  begin
    ModalResult := mrOk;
    Key := 0;
  end;
end;

procedure TMsgDialog.Paint;
var
  G: TGpGraphics;
  Accent, Soft: TColor;
  IconX, IconY, TextX, TextW: Integer;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  Accent := KindAccent(FKind);
  Soft := KindSoft(FKind);
  IconX := DIP(38);
  IconY := DIP(38);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillCircle(G, IconX, IconY, DIP(21), Soft);
    GfxEnd(G);
  end;
  DrawIconAt(Canvas, IconX - DIP(12), IconY - DIP(12), DIP(24), DIP(24), KindGlyph(FKind), 14, Accent);

  TextX := DIP(74);
  TextW := ClientWidth - TextX - DIP(30);
  DrawTextAt(Canvas, TextX, DIP(22), TextW, DIP(32), FTitle, 13, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
  SetCanvasFont(Canvas, 10, False, COL_SUBTEXT);
  DrawWrapped(Canvas, TextX, DIP(60), TextW, FMsgHeight, FMsg, taLeftJustify);
end;

function MsgDlg(AOwner: TComponent; const ATitle, AMsg: string; AKind: TLogKind): Integer;
var
  D: TMsgDialog;
begin
  D := TMsgDialog.CreateDialog(AOwner, ATitle, AMsg, AKind, False, '知道了', '', False);
  try
    Result := D.ShowModal;
  finally
    D.Free;
  end;
end;

function ConfirmDlg(AOwner: TComponent; const ATitle, AMsg, AConfirmCaption,
  ACancelCaption: string; ADanger: Boolean): Boolean;
var
  D: TMsgDialog;
begin
  D := TMsgDialog.CreateDialog(AOwner, ATitle, AMsg, lkWarn, True, AConfirmCaption, ACancelCaption, ADanger);
  try
    Result := D.ShowModal = mrOk;
  finally
    D.Free;
  end;
end;

{ ---------------- TUrlImportDialog ---------------- }

constructor TUrlImportDialog.CreateDialog(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  Color := COL_BG;
  Font.Name := UiFontName;
  Font.Size := 10;
  Caption := '从 URL 导入配置';
  BorderIcons := [biSystemMenu];
  KeyPreview := True;
  DoubleBuffered := True;
  ClientWidth := DIP(560);
  ClientHeight := DIP(330);
  FError := '';

  FUrlEdit := TEdit.Create(Self);
  FUrlEdit.Parent := Self;
  FUrlEdit.BorderStyle := bsNone;
  FUrlEdit.Color := COL_INPUT;
  FUrlEdit.Font.Name := UiFontName;
  FUrlEdit.Font.Size := 10;
  FUrlEdit.Font.Color := COL_TEXT;
  FUrlEdit.AutoSize := False;
  FUrlEdit.Left := DIP(36);
  FUrlEdit.Top := DIP(112);
  FUrlEdit.Width := ClientWidth - DIP(72);
  FUrlEdit.Height := DIP(24);
  FUrlEdit.TextHint := 'https://example.com/subscription.yaml';

  FNameEdit := TEdit.Create(Self);
  FNameEdit.Parent := Self;
  FNameEdit.BorderStyle := bsNone;
  FNameEdit.Color := COL_INPUT;
  FNameEdit.Font.Name := UiFontName;
  FNameEdit.Font.Size := 10;
  FNameEdit.Font.Color := COL_TEXT;
  FNameEdit.AutoSize := False;
  FNameEdit.Left := DIP(36);
  FNameEdit.Top := DIP(190);
  FNameEdit.Width := ClientWidth - DIP(72);
  FNameEdit.Height := DIP(24);
  FNameEdit.TextHint := '留空则使用订阅文件名或「订阅配置」';

  FEnableSwitch := TToggleSwitch.Create(Self);
  FEnableSwitch.Parent := Self;
  FEnableSwitch.Left := DIP(34);
  FEnableSwitch.Top := DIP(238);
  FEnableSwitch.Checked := True;

  FBtnOk := TFlatButton.Create(Self);
  FBtnOk.Parent := Self;
  FBtnOk.Width := DIP(112);
  FBtnOk.Height := DIP(38);
  FBtnOk.Caption := '下载并导入';
  FBtnOk.Glyph := GLYPH_DOWNLOAD;
  FBtnOk.Style := bsPrimary;
  FBtnOk.Left := ClientWidth - DIP(26) - FBtnOk.Width;
  FBtnOk.Top := ClientHeight - DIP(24) - FBtnOk.Height;
  FBtnOk.OnClick := @BtnOkClick;

  FBtnCancel := TFlatButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Width := DIP(92);
  FBtnCancel.Height := DIP(38);
  FBtnCancel.Caption := '取消';
  FBtnCancel.Style := bsSecondary;
  FBtnCancel.Left := FBtnOk.Left - DIP(12) - FBtnCancel.Width;
  FBtnCancel.Top := FBtnOk.Top;
  FBtnCancel.OnClick := @BtnCancelClick;

  OnKeyDown := @FormKeyDown;
  ActiveControl := FUrlEdit;
end;

procedure TUrlImportDialog.BtnOkClick(Sender: TObject);
var
  U: string;
begin
  U := Trim(FUrlEdit.Text);
  if (U = '') or ((Copy(LowerCase(U), 1, 7) <> 'http://') and (Copy(LowerCase(U), 1, 8) <> 'https://')) then
  begin
    FError := '请输入以 http:// 或 https:// 开头的订阅链接。';
    Invalidate;
    FUrlEdit.SetFocus;
    Exit;
  end;
  ModalResult := mrOk;
end;

procedure TUrlImportDialog.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TUrlImportDialog.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    ModalResult := mrCancel;
    Key := 0;
  end
  else if Key = VK_RETURN then
  begin
    BtnOkClick(nil);
    Key := 0;
  end;
end;

function TUrlImportDialog.GetUrl: string;
begin
  Result := Trim(FUrlEdit.Text);
end;

function TUrlImportDialog.GetName: string;
begin
  Result := Trim(FNameEdit.Text);
end;

function TUrlImportDialog.GetActivate: Boolean;
begin
  Result := FEnableSwitch.Checked;
end;

procedure TUrlImportDialog.Paint;
var
  G: TGpGraphics;
  FldW: Integer;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  DrawTextAt(Canvas, DIP(34), DIP(24), ClientWidth - DIP(68), DIP(34), '从 URL 导入配置', 15, True, COL_TEXT,
    taLeftJustify, UiFontName, tlCenter, False);
  DrawTextAt(Canvas, DIP(34), DIP(60), ClientWidth - DIP(68), DIP(24),
    '支持 Clash / Concord YAML 订阅链接，下载后会自动校验配置。', 9, False, COL_SUBTEXT,
    taLeftJustify, UiFontName, tlCenter, False);

  FldW := ClientWidth - DIP(64);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    FillRoundRect(G, DIP(32), DIP(98), FldW, DIP(44), DIP(10), COL_INPUT);
    DrawRoundRect(G, DIP(32), DIP(98), FldW - 1, DIP(44) - 1, DIP(10), 1, COL_BORDER);
    FillRoundRect(G, DIP(32), DIP(176), FldW, DIP(44), DIP(10), COL_INPUT);
    DrawRoundRect(G, DIP(32), DIP(176), FldW - 1, DIP(44) - 1, DIP(10), 1, COL_BORDER);
    FillRoundRect(G, DIP(26), DIP(232), DIP(50), DIP(30), DIP(15), COL_SURFACE);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, DIP(34), DIP(76), DIP(200), DIP(20), '订阅链接', 9, True, COL_SUBTEXT);
  DrawTextAt(Canvas, DIP(34), DIP(154), DIP(200), DIP(20), '配置名称（可选）', 9, True, COL_SUBTEXT);
  DrawTextAt(Canvas, DIP(88), DIP(232), DIP(260), DIP(30), '导入后立即启用', 9, False, COL_TEXT);
  if FError <> '' then
    DrawTextAt(Canvas, DIP(34), DIP(270), ClientWidth - DIP(220), DIP(24), FError, 9, False, COL_RED);
end;

function UrlImportDlg(AOwner: TComponent; out Url, Name: string; out Activate: Boolean): Boolean;
var
  D: TUrlImportDialog;
begin
  Url := '';
  Name := '';
  Activate := True;
  D := TUrlImportDialog.CreateDialog(AOwner);
  try
    Result := D.ShowModal = mrOk;
    if Result then
    begin
      Url := D.Url;
      Name := D.ProfileName;
      Activate := D.Activate;
    end;
  finally
    D.Free;
  end;
end;

{ ---------------- TProfileEditorDialog ---------------- }

constructor TProfileEditorDialog.CreateDialog(AOwner: TComponent; const AName, AYAML: string);
var
  W, H: Integer;
begin
  inherited CreateNew(AOwner);
  FProfileName := AName;
  Scaled := False;
  BorderStyle := bsSizeable;
  Position := poOwnerFormCenter;
  Color := COL_BG;
  Font.Name := UiFontName;
  Font.Size := 10;
  Caption := '编辑配置 - ' + AName;
  KeyPreview := True;
  DoubleBuffered := True;

  W := Min(DIP(980), WorkAreaW - DIP(80));
  H := Min(DIP(720), WorkAreaH - DIP(80));
  if W < DIP(620) then W := DIP(620);
  if H < DIP(440) then H := DIP(440);
  ClientWidth := W;
  ClientHeight := H;
  Constraints.MinWidth := DIP(600);
  Constraints.MinHeight := DIP(420);

  FMemo := TMemo.Create(Self);
  FMemo.Parent := Self;
  FMemo.Color := COL_EDITOR;
  FMemo.Font.Name := MONO_FONT;
  FMemo.Font.Size := 10;
  FMemo.Font.Color := COL_TEXT;
  FMemo.BorderStyle := bsNone;
  FMemo.ScrollBars := ssAutoBoth;
  FMemo.WordWrap := False;
  FMemo.WantTabs := True;
  FMemo.Lines.Text := StringReplace(AYAML, #13#10, #10, [rfReplaceAll]);
  FMemo.Anchors := [];

  FBtnSave := TFlatButton.Create(Self);
  FBtnSave.Parent := Self;
  FBtnSave.Width := DIP(108);
  FBtnSave.Height := DIP(38);
  FBtnSave.Caption := '保存';
  FBtnSave.Glyph := GLYPH_CHECK;
  FBtnSave.Style := bsPrimary;
  FBtnSave.Anchors := [];
  FBtnSave.OnClick := @BtnSaveClick;

  FBtnCancel := TFlatButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Width := DIP(96);
  FBtnCancel.Height := DIP(38);
  FBtnCancel.Caption := '取消';
  FBtnCancel.Style := bsSecondary;
  FBtnCancel.Anchors := [];
  FBtnCancel.OnClick := @BtnCancelClick;

  OnKeyDown := @FormKeyDown;
  OnResize := @FormResized;
  FormResized(Self);
end;

procedure TProfileEditorDialog.FormResized(Sender: TObject);
var
  BtnY: Integer;
begin
  if (FMemo = nil) or (FBtnSave = nil) then Exit;
  FMemo.Left := DIP(24);
  FMemo.Top := DIP(22);
  FMemo.Width := ClientWidth - DIP(48);
  FMemo.Height := ClientHeight - DIP(22) - DIP(70) - DIP(12);
  if FMemo.Height < DIP(100) then FMemo.Height := DIP(100);
  BtnY := ClientHeight - DIP(20) - DIP(38);
  FBtnSave.Left := ClientWidth - DIP(24) - FBtnSave.Width;
  FBtnSave.Top := BtnY;
  FBtnCancel.Left := FBtnSave.Left - DIP(12) - FBtnCancel.Width;
  FBtnCancel.Top := BtnY;
  Invalidate;
end;

procedure TProfileEditorDialog.BtnSaveClick(Sender: TObject);
begin
  ModalResult := mrOk;
end;

procedure TProfileEditorDialog.BtnCancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TProfileEditorDialog.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    ModalResult := mrCancel;
    Key := 0;
  end
  else if (Key = VK_RETURN) and (ssCtrl in Shift) then
  begin
    ModalResult := mrOk;
    Key := 0;
  end;
end;

procedure TProfileEditorDialog.Paint;
var
  G: TGpGraphics;
begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    DrawRoundRect(G, DIP(22), DIP(20), FMemo.Width + DIP(2), FMemo.Height + DIP(2), DIP(6), 1, COL_BORDER);
    GfxEnd(G);
  end;
  DrawTextAt(Canvas, DIP(26), ClientHeight - DIP(58), ClientWidth - DIP(280), DIP(36),
    'YAML 配置  ·  Ctrl+Enter 保存  ·  Esc 取消', 9, False, COL_MUTED);
end;

function TProfileEditorDialog.GetYAML: string;
begin
  Result := FMemo.Lines.Text;
end;

function ProfileEditorDlg(AOwner: TComponent; const AName, AYAML: string; out NewYAML: string): Boolean;
var
  D: TProfileEditorDialog;
begin
  NewYAML := AYAML;
  D := TProfileEditorDialog.CreateDialog(AOwner, AName, AYAML);
  try
    Result := D.ShowModal = mrOk;
    if Result then
      NewYAML := D.GetYAML;
  finally
    D.Free;
  end;
end;

end.
