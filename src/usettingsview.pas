unit usettingsview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, StdCtrls, ExtCtrls, Forms, Types, Math,
  Clipbrd, uutil, umodel, ucontrols;

type
  TSettingsFolderEvent = procedure(Kind: Integer) of object;

  TSettingsScrollBox = class(TScrollBox)
  public
    procedure RefreshRanges;
  end;

  TSettingsView = class(TPanel)
  private
    FScroll: TSettingsScrollBox;
    FContent: TPanel;
    FSec: array[0..3] of TPanel;
    FSecTitle: array[0..3] of TLabel;
    FEdMixedBox, FEdCtrlBox, FSecretBox, FEdTestBox, FEdSubUABox: TPanel;
    FEdMixed, FEdCtrl, FEdSecret, FEdTestUrl, FEdSubUA: TEdit;
    FBtnCopySecret: TFlatButton;
    FCopyHintTimer: TTimer;
    FBtnLogLevel: TFlatButton;
    FLogLevelIdx: Integer;
    FSwAllowLan, FSwAutoStart, FSwAutoRun, FSwAutoProxy, FSwProxyLan: TToggleSwitch;
    FRowTitle: array[0..9] of TLabel;
    FRowDesc: array[0..9] of TLabel;
    FRowCtl: array[0..9] of TControl;
    FRowSec, FRowIdx, FRowCtlW: array[0..9] of Integer;
    FRowCount: Integer;
    FLblCoreInfo, FLblCorePath: TLabel;
    FBtnOpenData, FBtnOpenProfiles, FBtnOpenCore: TFlatButton;
    FBtnSave, FBtnReset: TFlatButton;
    FLblSaveHint: TLabel;
    FOnSave: TNotifyEvent;
    FOnReset: TNotifyEvent;
    FOnOpenFolder: TSettingsFolderEvent;
    function MakeLabel(AParent: TWinControl; const ACaption: string; ASize: Integer; ABold: Boolean; AColor: TColor): TLabel;
    function MakeEditBox(ASection: TPanel; out AEdit: TEdit; const AText: string): TPanel;
    function AddRow(ASec, ARow: Integer; const ATitle, ADesc: string; ACtl: TControl; ACtlW: Integer): Integer;
    procedure BtnSaveClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnOpenDataClick(Sender: TObject);
    procedure BtnOpenProfilesClick(Sender: TObject);
    procedure BtnOpenCoreClick(Sender: TObject);
    procedure BtnLogLevelClick(Sender: TObject);
    procedure BtnCopySecretClick(Sender: TObject);
    procedure CopyHintTimerTick(Sender: TObject);
    procedure UpdateLogLevelButton;
    procedure LayoutAll;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure LoadFromSettings(const S: TAppSettings);
    function ApplyToSettings(var S: TAppSettings; out Err: string): Boolean;
    procedure SetCoreInfo(ARunning: Boolean; const AVersion, ACorePath, ADataDir: string);
    property OnSave: TNotifyEvent read FOnSave write FOnSave;
    property OnReset: TNotifyEvent read FOnReset write FOnReset;
    property OnOpenFolder: TSettingsFolderEvent read FOnOpenFolder write FOnOpenFolder;
  end;

implementation

const
  LogLevelItems: array[0..4] of string = ('error', 'warning', 'info', 'debug', 'silent');

procedure TSettingsScrollBox.RefreshRanges;
begin
  UpdateScrollBars;
end;

constructor TSettingsView.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(AOwner);
  Color := COL_BG;
  BevelOuter := bvNone;
  BorderStyle := bsNone;
  FRowCount := 0;

  FScroll := TSettingsScrollBox.Create(Self);
  FScroll.Parent := Self;
  FScroll.Align := alClient;
  FScroll.BorderStyle := bsNone;
  FScroll.Color := COL_BG;
  FScroll.AutoScroll := True;
  FScroll.HorzScrollBar.Visible := False;
  FScroll.VertScrollBar.Tracking := True;

  FContent := TPanel.Create(Self);
  FContent.Parent := FScroll;
  FContent.BevelOuter := bvNone;
  FContent.BorderStyle := bsNone;
  FContent.Color := COL_BG;
  FContent.Anchors := [akLeft, akTop];

  for I := 0 to 3 do
  begin
    FSec[I] := TPanel.Create(Self);
    FSec[I].Parent := FContent;
    FSec[I].BevelOuter := bvNone;
    FSec[I].BorderStyle := bsNone;
    FSec[I].Color := COL_SURFACE;
    FSecTitle[I] := MakeLabel(FSec[I], '', 12, True, COL_TEXT);
  end;
  FSecTitle[0].Caption := '代理与端口';
  FSecTitle[1].Caption := '启动与系统';
  FSecTitle[2].Caption := '延迟测试';
  FSecTitle[3].Caption := '核心与数据';

  // Section 0 controls
  FEdMixedBox := MakeEditBox(FSec[0], FEdMixed, '7890');
  FEdMixed.MaxLength := 5;
  FEdCtrlBox := MakeEditBox(FSec[0], FEdCtrl, '9090');
  FEdCtrl.MaxLength := 5;
  FSecretBox := TPanel.Create(Self);
  FSecretBox.Parent := FSec[0];
  FSecretBox.BevelOuter := bvNone;
  FSecretBox.BorderStyle := bsNone;
  FSecretBox.Color := COL_INPUT;
  FEdSecret := TEdit.Create(Self);
  FEdSecret.Parent := FSecretBox;
  FEdSecret.BorderStyle := bsNone;
  FEdSecret.Color := COL_INPUT;
  FEdSecret.Font.Name := UiFontName;
  FEdSecret.Font.Size := 10;
  FEdSecret.Font.Color := COL_TEXT;
  FEdSecret.AutoSize := False;
  FEdSecret.MaxLength := 128;
  FBtnCopySecret := TFlatButton.Create(Self);
  FBtnCopySecret.Parent := FSecretBox;
  FBtnCopySecret.Caption := '复制';
  FBtnCopySecret.Glyph := GLYPH_COPY;
  FBtnCopySecret.Style := bsSecondary;
  FBtnCopySecret.FontSize := 9;
  FBtnCopySecret.OnClick := @BtnCopySecretClick;
  FCopyHintTimer := TTimer.Create(Self);
  FCopyHintTimer.Interval := 1500;
  FCopyHintTimer.Enabled := False;
  FCopyHintTimer.OnTimer := @CopyHintTimerTick;
  FSwAllowLan := TToggleSwitch.Create(Self);
  FSwAllowLan.Parent := FSec[0];
  FBtnLogLevel := TFlatButton.Create(Self);
  FBtnLogLevel.Parent := FSec[0];
  FBtnLogLevel.Style := bsSecondary;
  FBtnLogLevel.Glyph := GLYPH_CHEVRON_DOWN;
  FBtnLogLevel.Width := DIP(150);
  FBtnLogLevel.Height := DIP(36);
  FBtnLogLevel.OnClick := @BtnLogLevelClick;
  FLogLevelIdx := 2;
  UpdateLogLevelButton;

  AddRow(0, 0, '混合代理端口', 'HTTP / SOCKS5 共用端口，Windows 系统代理将指向此端口', FEdMixedBox, 150);
  AddRow(0, 1, '控制端口', 'Concord RESTful API 端口，仅监听 127.0.0.1', FEdCtrlBox, 150);
  AddRow(0, 2, '控制接口 Token（9090）', '127.0.0.1:9090 的 Bearer Token；外部脚本调用控制接口时使用，留空则免鉴权', FSecretBox, 348);
  AddRow(0, 3, '允许局域网连接', '允许同一局域网内的其他设备使用此代理', FSwAllowLan, 46);
  AddRow(0, 4, '日志等级', '点击切换日志等级：error / warning / info / debug / silent', FBtnLogLevel, 150);
  FSwProxyLan := TToggleSwitch.Create(Self);
  FSwProxyLan.Parent := FSec[0];
  AddRow(0, 5, '代理局域网与 Tailscale', '开启后 192.168.0.0/16、10.0.0.0/8、172.16.0.0/12 与 Tailscale 100.64.0.0/10 也走代理，需重启核心', FSwProxyLan, 46);

  // Section 1 controls
  FSwAutoStart := TToggleSwitch.Create(Self);
  FSwAutoStart.Parent := FSec[1];
  FSwAutoRun := TToggleSwitch.Create(Self);
  FSwAutoRun.Parent := FSec[1];
  FSwAutoProxy := TToggleSwitch.Create(Self);
  FSwAutoProxy.Parent := FSec[1];
  AddRow(1, 0, '自动启动核心', '打开 lazarus-clash 后自动启动 Concord 核心', FSwAutoStart, 46);
  AddRow(1, 1, '随系统启动', '登录 Windows 后自动启动 lazarus-clash', FSwAutoRun, 46);
  AddRow(1, 2, '自动启用系统代理', '核心启动成功后自动开启 Windows 系统代理', FSwAutoProxy, 46);

  // Section 2 controls
  FEdTestBox := MakeEditBox(FSec[2], FEdTestUrl, 'https://www.gstatic.com/generate_204');
  AddRow(2, 0, '延迟测试地址', '返回 204 的 URL，用于节点测速与健康检查', FEdTestBox, 380);
  FEdSubUABox := MakeEditBox(FSec[2], FEdSubUA, 'clash-verge/v2.4.2');
  FEdSubUA.MaxLength := 256;
  AddRow(2, 1, '订阅下载 User-Agent', '下载订阅时优先使用的 UA；失败时会自动尝试 clash-verge / ClashforWindows / 浏览器 UA', FEdSubUABox, 380);

  // Section 3 controls
  FLblCoreInfo := MakeLabel(FSec[3], 'Concord 核心', 10, True, COL_TEXT);
  FLblCorePath := MakeLabel(FSec[3], '', 9, False, COL_MUTED);
  FBtnOpenData := TFlatButton.Create(Self);
  FBtnOpenData.Parent := FSec[3];
  FBtnOpenData.Caption := '打开数据目录';
  FBtnOpenData.Glyph := GLYPH_FOLDER_OPEN;
  FBtnOpenData.Style := bsSecondary;
  FBtnOpenData.Width := DIP(132);
  FBtnOpenData.Height := DIP(36);
  FBtnOpenData.OnClick := @BtnOpenDataClick;
  FBtnOpenProfiles := TFlatButton.Create(Self);
  FBtnOpenProfiles.Parent := FSec[3];
  FBtnOpenProfiles.Caption := '打开配置目录';
  FBtnOpenProfiles.Glyph := GLYPH_FOLDER;
  FBtnOpenProfiles.Style := bsSecondary;
  FBtnOpenProfiles.Width := DIP(132);
  FBtnOpenProfiles.Height := DIP(36);
  FBtnOpenProfiles.OnClick := @BtnOpenProfilesClick;
  FBtnOpenCore := TFlatButton.Create(Self);
  FBtnOpenCore.Parent := FSec[3];
  FBtnOpenCore.Caption := '打开核心目录';
  FBtnOpenCore.Glyph := GLYPH_FOLDER_OPEN;
  FBtnOpenCore.Style := bsSecondary;
  FBtnOpenCore.Width := DIP(132);
  FBtnOpenCore.Height := DIP(36);
  FBtnOpenCore.OnClick := @BtnOpenCoreClick;

  // Bottom action row
  FLblSaveHint := MakeLabel(FContent, '修改端口或密钥后点击「保存并应用」，运行中的核心会自动重启。', 9, False, COL_MUTED);
  FBtnSave := TFlatButton.Create(Self);
  FBtnSave.Parent := FContent;
  FBtnSave.Caption := '保存并应用';
  FBtnSave.Glyph := GLYPH_CHECK;
  FBtnSave.Style := bsPrimary;
  FBtnSave.FontSize := 10;
  FBtnSave.OnClick := @BtnSaveClick;
  FBtnReset := TFlatButton.Create(Self);
  FBtnReset.Parent := FContent;
  FBtnReset.Caption := '恢复默认';
  FBtnReset.Glyph := GLYPH_REFRESH;
  FBtnReset.Style := bsSecondary;
  FBtnReset.FontSize := 10;
  FBtnReset.OnClick := @BtnResetClick;

  LayoutAll;
end;

function TSettingsView.MakeLabel(AParent: TWinControl; const ACaption: string; ASize: Integer;
  ABold: Boolean; AColor: TColor): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.AutoSize := False;
  Result.WordWrap := False;
  Result.ShowAccelChar := False;
  Result.Transparent := False;
  Result.Color := AParent.Color;
  Result.Font.Name := UiFontName;
  Result.Font.Size := ASize;
  if ABold then Result.Font.Style := [fsBold] else Result.Font.Style := [];
  Result.Font.Color := AColor;
end;

function TSettingsView.MakeEditBox(ASection: TPanel; out AEdit: TEdit; const AText: string): TPanel;
begin
  Result := TPanel.Create(Self);
  Result.Parent := ASection;
  Result.BevelOuter := bvNone;
  Result.BorderStyle := bsNone;
  Result.Color := COL_INPUT;
  AEdit := TEdit.Create(Self);
  AEdit.Parent := Result;
  AEdit.Align := alClient;
  AEdit.BorderStyle := bsNone;
  AEdit.Color := COL_INPUT;
  AEdit.Font.Name := UiFontName;
  AEdit.Font.Size := 10;
  AEdit.Font.Color := COL_TEXT;
  AEdit.AutoSize := False;
  AEdit.Text := AText;
  AEdit.BorderSpacing.Left := DIP(12);
  AEdit.BorderSpacing.Right := DIP(10);
  AEdit.BorderSpacing.Top := DIP(7);
  AEdit.BorderSpacing.Bottom := DIP(7);
end;

function TSettingsView.AddRow(ASec, ARow: Integer; const ATitle, ADesc: string; ACtl: TControl;
  ACtlW: Integer): Integer;
var
  I: Integer;
begin
  I := FRowCount;
  if I > High(FRowTitle) then Exit;
  FRowSec[I] := ASec;
  FRowIdx[I] := ARow;
  FRowCtlW[I] := ACtlW;
  FRowCtl[I] := ACtl;
  FRowTitle[I] := MakeLabel(FSec[ASec], ATitle, 10, True, COL_TEXT);
  FRowDesc[I] := MakeLabel(FSec[ASec], ADesc, 9, False, COL_SUBTEXT);
  Inc(FRowCount);
  Result := I;
end;

procedure TSettingsView.LayoutAll;
const
  SecHeights: array[0..3] of Integer = (396, 228, 172, 150);
var
  M, TopY, W, SecW, TotalH, I, RowY, CtlW, CtlH, CtlLeft, TextW, H: Integer;
  Sec: TPanel;
  BtnW, BtnH, BtnX, BtnY: Integer;
begin
  if FScroll = nil then Exit;
  M := DIP(24);
  W := FScroll.ClientWidth;
  if W <= 0 then W := ClientWidth;
  SecW := W - 2 * M;
  if SecW < DIP(500) then SecW := DIP(500);
  TopY := DIP(16);

  FContent.Width := W;

  for I := 0 to 3 do
  begin
    FSec[I].Left := M;
    FSec[I].Top := TopY;
    FSec[I].Width := SecW;
    FSec[I].Height := DIP(SecHeights[I]);
    FSecTitle[I].SetBounds(DIP(24), DIP(14), SecW - DIP(48), DIP(26));
    Inc(TopY, DIP(SecHeights[I]) + DIP(14));
  end;

  // rows
  for I := 0 to FRowCount - 1 do
  begin
    Sec := FSec[FRowSec[I]];
    CtlW := DIP(FRowCtlW[I]);
    if FRowCtl[I] is TToggleSwitch then CtlH := DIP(26)
    else if FRowCtl[I] is TFlatButton then CtlH := DIP(36)
    else CtlH := DIP(38);
    CtlLeft := Sec.Width - DIP(24) - CtlW;
    RowY := DIP(48) + FRowIdx[I] * DIP(56);
    FRowCtl[I].SetBounds(CtlLeft, RowY + (DIP(56) - CtlH) div 2, CtlW, CtlH);
    if FRowCtl[I] = FSecretBox then
    begin
      FEdSecret.SetBounds(DIP(12), DIP(7), FSecretBox.Width - DIP(12) - DIP(90), DIP(24));
      FBtnCopySecret.SetBounds(FSecretBox.Width - DIP(84), DIP(6), DIP(74), DIP(26));
    end;
    TextW := CtlLeft - DIP(18) - DIP(24);
    if TextW < DIP(80) then TextW := DIP(80);
    FRowTitle[I].SetBounds(DIP(24), RowY + DIP(5), TextW, DIP(22));
    FRowDesc[I].SetBounds(DIP(24), RowY + DIP(26), TextW, DIP(20));
  end;

  // section 3 (core info)
  Sec := FSec[3];
  FLblCoreInfo.SetBounds(DIP(24), DIP(46), Sec.Width - DIP(48), DIP(22));
  FLblCorePath.SetBounds(DIP(24), DIP(68), Sec.Width - DIP(48), DIP(20));
  BtnY := DIP(98);
  FBtnOpenData.SetBounds(DIP(24), BtnY, DIP(132), DIP(36));
  FBtnOpenProfiles.SetBounds(DIP(24) + DIP(142), BtnY, DIP(132), DIP(36));
  FBtnOpenCore.SetBounds(DIP(24) + DIP(284), BtnY, DIP(132), DIP(36));

  // bottom action row
  BtnW := DIP(140);
  BtnH := DIP(40);
  BtnX := M + SecW - BtnW;
  BtnY := TopY + DIP(2);
  FBtnSave.SetBounds(BtnX, BtnY, BtnW, BtnH);
  FBtnReset.SetBounds(BtnX - DIP(12) - DIP(116), BtnY, DIP(116), BtnH);
  FLblSaveHint.SetBounds(M, BtnY, SecW - BtnW - DIP(116) - DIP(36), BtnH);
  TotalH := BtnY + BtnH + DIP(20);
  if TotalH < FScroll.ClientHeight then TotalH := FScroll.ClientHeight;

  FContent.Height := TotalH;
  FScroll.RefreshRanges;
end;

procedure TSettingsView.Resize;
begin
  inherited Resize;
  if FScroll <> nil then
    LayoutAll;
end;

procedure TSettingsView.LoadFromSettings(const S: TAppSettings);
var
  I: Integer;
begin
  FEdMixed.Text := IntToStr(S.MixedPort);
  FEdCtrl.Text := IntToStr(S.ControllerPort);
  FEdSecret.Text := S.Secret;
  FEdTestUrl.Text := S.TestUrl;
  FEdSubUA.Text := S.SubscriptionUA;
  FLogLevelIdx := 2;
  for I := 0 to High(LogLevelItems) do
    if LogLevelItems[I] = LowerCase(S.LogLevel) then
    begin
      FLogLevelIdx := I;
      Break;
    end;
  UpdateLogLevelButton;
  FSwAllowLan.Checked := S.AllowLan;
  FSwProxyLan.Checked := S.ProxyLanTailscale;
  FSwAutoStart.Checked := S.AutoStartCore;
  FSwAutoRun.Checked := S.AutoRun;
  FSwAutoProxy.Checked := S.AutoSystemProxy;
end;

function TSettingsView.ApplyToSettings(var S: TAppSettings; out Err: string): Boolean;
var
  MP, CP: Integer;
  U: string;
begin
  Result := False;
  Err := '';
  MP := StrToIntDef(Trim(FEdMixed.Text), -1);
  if (MP < 1) or (MP > 65535) then
  begin
    Err := '混合代理端口必须是 1–65535 之间的整数。';
    Exit;
  end;
  CP := StrToIntDef(Trim(FEdCtrl.Text), -1);
  if (CP < 1) or (CP > 65535) then
  begin
    Err := '控制端口必须是 1–65535 之间的整数。';
    Exit;
  end;
  if MP = CP then
  begin
    Err := '混合代理端口与控制端口不能相同。';
    Exit;
  end;
  U := Trim(FEdTestUrl.Text);
  if (Copy(LowerCase(U), 1, 7) <> 'http://') and (Copy(LowerCase(U), 1, 8) <> 'https://') then
  begin
    Err := '延迟测试地址必须以 http:// 或 https:// 开头。';
    Exit;
  end;
  S.MixedPort := MP;
  S.ControllerPort := CP;
  S.Secret := Trim(FEdSecret.Text);
  S.TestUrl := U;
  S.SubscriptionUA := Trim(FEdSubUA.Text);
  S.LogLevel := LogLevelItems[FLogLevelIdx];
  S.AllowLan := FSwAllowLan.Checked;
  S.ProxyLanTailscale := FSwProxyLan.Checked;
  S.AutoStartCore := FSwAutoStart.Checked;
  S.AutoRun := FSwAutoRun.Checked;
  S.AutoSystemProxy := FSwAutoProxy.Checked;
  Result := True;
end;

procedure TSettingsView.SetCoreInfo(ARunning: Boolean; const AVersion, ACorePath, ADataDir: string);
const
  GlyphOk = GLYPH_CHECK_CIRCLE;
var
  StateText: string;
begin
  if AVersion <> '' then
  begin
    if ARunning then StateText := '运行中' else StateText := '已就绪';
    FLblCoreInfo.Caption := 'Concord ' + AVersion + '  ·  ' + StateText;
    FLblCoreInfo.Font.Color := COL_TEXT;
  end
  else
  begin
    FLblCoreInfo.Caption := 'Concord 核心未找到';
    FLblCoreInfo.Font.Color := COL_RED;
  end;
  if ACorePath <> '' then
    FLblCorePath.Caption := '核心路径：' + ACorePath + '    数据目录：' + ADataDir
  else
    FLblCorePath.Caption := '请将 concord.exe 与 concord_tsnet.dll 放入 core 目录，或放置 concord 发行 zip 让程序自动解压。';
end;

procedure TSettingsView.BtnSaveClick(Sender: TObject);
begin
  if Assigned(FOnSave) then FOnSave(Self);
end;

procedure TSettingsView.BtnResetClick(Sender: TObject);
begin
  if Assigned(FOnReset) then FOnReset(Self);
end;

procedure TSettingsView.BtnOpenDataClick(Sender: TObject);
begin
  if Assigned(FOnOpenFolder) then FOnOpenFolder(0);
end;

procedure TSettingsView.BtnOpenProfilesClick(Sender: TObject);
begin
  if Assigned(FOnOpenFolder) then FOnOpenFolder(1);
end;

procedure TSettingsView.BtnOpenCoreClick(Sender: TObject);
begin
  if Assigned(FOnOpenFolder) then FOnOpenFolder(2);
end;

procedure TSettingsView.BtnCopySecretClick(Sender: TObject);
begin
  Clipboard.AsText := Trim(FEdSecret.Text);
  FBtnCopySecret.Caption := '已复制';
  FBtnCopySecret.Glyph := GLYPH_CHECK;
  FCopyHintTimer.Enabled := False;
  FCopyHintTimer.Enabled := True;
end;

procedure TSettingsView.CopyHintTimerTick(Sender: TObject);
begin
  FCopyHintTimer.Enabled := False;
  FBtnCopySecret.Caption := '复制';
  FBtnCopySecret.Glyph := GLYPH_COPY;
end;

procedure TSettingsView.UpdateLogLevelButton;
begin
  FBtnLogLevel.Caption := LogLevelItems[FLogLevelIdx];
end;

procedure TSettingsView.BtnLogLevelClick(Sender: TObject);
begin
  FLogLevelIdx := (FLogLevelIdx + 1) mod Length(LogLevelItems);
  UpdateLogLevelButton;
end;

end.
