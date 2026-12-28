unit umain;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, StdCtrls, Types,
  Math, Windows, ShellApi, LCLType, Clipbrd, Menus,
  uutil, ugfx, umodel, ucore, ucontrols, udialogs, ubaseview, ushell,
  udashboardview, uproxyview, uprofileview, uconnview, uruleview, ulogview, usettingsview,
  uprofilejob;

type
  TProfileJobKind = (pjkImportUrl, pjkUpdate);

  TMainForm = class(TForm)
  private
    FCore: TCoreManager;
    FSidebar: TSidebar;
    FHeader: THeaderBar;
    FHost: TPanel;
    FPageArea: TPanel;
    FPages: array[0..6] of TWinControl;
    FDashboard: TDashboardView;
    FProxies: TProxyView;
    FProfiles: TProfileView;
    FConns: TConnectionsView;
    FRules: TRuleView;
    FLogs: TLogsView;
    FSettings: TSettingsView;
    FToast: TToastPanel;
    FTaskPanel: TTaskPanel;
    FTimer: TTimer;
    FAutoTimer: TTimer;
    FTaskTimer: TTimer;
    FProfileJob: TProfileJob;
    FJobKind: TProfileJobKind;
    FJobUrl: string;
    FJobName: string;
    FJobActivate: Boolean;
    FJobProfileId: string;
    FJobProfileName: string;
    FJobStartTick: QWord;
    FJobCancelling: Boolean;
    FPendingAutoTest: Boolean;
    FUpdateQueue: TStringList;
    FNextAutoUpdate: QWord;
    FCurrentPage: Integer;
    FBusy: Boolean;
    FTickCount: Integer;
    FToastUntil: QWord;
    FShown: Boolean;
    FInitError: string;
    FLastConnPoll: QWord;
    FPrevUp, FPrevDown: Int64;
    FHasPrevTotals: Boolean;
    FUpRate, FDownRate: Double;
    FSnapshot: TConnSnapshot;
    FClosing: Boolean;
    FExitRequested: Boolean;
    FTrayIcon: TTrayIcon;
    FTrayMenu: TPopupMenu;
    FTrayRule: TMenuItem;
    FTrayGlobal: TMenuItem;
    FTrayDirect: TMenuItem;
    FTrayProxy: TMenuItem;

    procedure BuildUi;
    procedure SetupTrayIcon;
    procedure UpdateTrayMenu;
    procedure TrayMenuPopup(Sender: TObject);
    procedure TrayShowClick(Sender: TObject);
    procedure TrayExitClick(Sender: TObject);
    procedure TrayModeClick(Sender: TObject);
    procedure TrayProxyClick(Sender: TObject);
    procedure ShowMainWindow;
    procedure FormShown(Sender: TObject);
    procedure FormClosing(Sender: TObject; var AAction: TCloseAction);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure SidebarNavigate(Sender: TObject);
    procedure HeaderCoreClick(Sender: TObject);
    procedure HeaderProxyClick(Sender: TObject);
    procedure AutoTimerTick(Sender: TObject);
    procedure MainTimerTick(Sender: TObject);
    procedure TaskTimerTick(Sender: TObject);
    procedure TaskCancelClick(Sender: TObject);
    procedure StartUrlImportJob(const Url, AName: string; AActivate: Boolean);
    procedure StartUrlUpdateJob(const Pr: TProfile);
    procedure AutoRefreshSubscription;
    procedure EnqueueAutoUpdates;
    procedure StartNextQueuedUpdate;
    procedure ProfileAutoUpdateChanged(AutoOn: Boolean; AMinutes: Integer);
    procedure QueueAutoDelayTest;
    procedure FinalizeProfileJob;
    procedure ShowPage(Index: Integer);
    procedure UpdateChrome;
    procedure UpdateSettingsInfo;
    procedure DoStartCore(AAuto: Boolean);
    procedure DoStopCore;
    procedure RefreshAfterCoreChange;
    procedure DashboardModeChange(const Mode: string);
    procedure DashboardOpenProfiles(Sender: TObject);
    procedure ProfileAction(AAction: Integer; const ProfileId: string);
    procedure Notify(const Msg: string; Kind: TLogKind);
    procedure ShowToast(const Msg: string; Kind: TLogKind = lkInfo);
    procedure SettingsSave(Sender: TObject);
    procedure SettingsReset(Sender: TObject);
    procedure SettingsOpenFolder(Kind: Integer);
    function UseProfile(const Id: string; AShowError: Boolean = True): Boolean;
    function ApplyValidation(const YAML: string; out CleanMsg: string): Boolean;
    function SaveProfileYaml(const Id, YAML: string; out Err: string): Boolean;
    procedure ImportFile;
    procedure ImportUrl;
    procedure NewProfile;
    procedure EditProfile(const Id: string);
    procedure UpdateProfile(const Id: string);
    procedure DeleteProfile(const Id: string);
    procedure HandleUnexpectedExit;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

implementation

const
  PageTitles: array[0..6] of string =
    ('仪表盘', '代理', '订阅', '连接', '规则', '日志', '设置');
  PageSubtitles: array[0..6] of string =
    ('实时掌握核心状态与网络流量',
     '管理代理组与节点，测试连接延迟',
     '导入、编辑并切换你的配置文件',
     '查看当前活动连接与流量使用情况',
     '查看分流规则与命中统计',
     '核心运行日志与客户端事件',
     '端口、启动选项与核心管理');

function GuessNameFromUrl(const Url: string): string;
var
  U: string;
  P: Integer;
begin
  U := Trim(Url);
  P := Pos('?', U);
  if P > 0 then U := Copy(U, 1, P - 1);
  P := Pos('#', U);
  if P > 0 then U := Copy(U, 1, P - 1);
  while (U <> '') and (U[Length(U)] = '/') do Delete(U, Length(U), 1);
  P := LastDelimiter('/', U);
  if P > 0 then U := Copy(U, P + 1, MaxInt);
  U := ChangeFileExt(U, '');
  if (U = '') or (LowerCase(U) = 'download') or (LowerCase(U) = 'sub') then
    U := '订阅配置';
  if Length(U) > 40 then
    U := Copy(U, 1, 40);
  Result := U;
end;

function UniqueProfileName(FCore: TCoreManager; const Base: string): string;
var
  I, N: Integer;
  Name: string;
  Used: Boolean;
  Pr: TProfile;
begin
  Name := Base;
  for N := 1 to 999 do
  begin
    if N > 1 then Name := Base + ' ' + IntToStr(N) else Name := Base;
    Used := False;
    for I := 0 to FCore.Profiles.Count - 1 do
    begin
      Pr := FCore.Profiles.Item(I);
      if Pr.Name = Name then
      begin
        Used := True;
        Break;
      end;
    end;
    if not Used then Exit(Name);
  end;
  Result := Base + ' ' + IntToHex(GetTickCount64, 4);
end;

{ ---------------- TMainForm ---------------- }

constructor TMainForm.Create(AOwner: TComponent);
var
  Err: string;
  DataDir: string;
begin
  inherited CreateNew(AOwner);
  FClosing := False;
  FExitRequested := False;
  FTrayIcon := nil;
  FTrayMenu := nil;
  FTrayRule := nil;
  FTrayGlobal := nil;
  FTrayDirect := nil;
  FTrayProxy := nil;
  FShown := False;
  FCurrentPage := 0;
  FBusy := False;
  FTickCount := 0;
  FToastUntil := 0;
  FProfileJob := nil;
  FUpdateQueue := TStringList.Create;
  FNextAutoUpdate := 0;
  FTaskTimer := nil;
  FJobCancelling := False;
  FPendingAutoTest := False;
  FJobStartTick := 0;
  FJobKind := pjkImportUrl;
  FJobUrl := '';
  FJobName := '';
  FJobActivate := False;
  FJobProfileId := '';
  FJobProfileName := '';
  FLastConnPoll := 0;
  FHasPrevTotals := False;
  FUpRate := 0;
  FDownRate := 0;
  FillChar(FSnapshot, SizeOf(FSnapshot), 0);
  FInitError := '';

  Scaled := False;
  Caption := APP_NAME + ' - 桌面代理客户端';
  Color := COL_BG;
  Font.Name := UiFontName;
  Font.Size := 10;
  Position := poScreenCenter;
  BorderStyle := bsSizeable;
  DoubleBuffered := True;
  KeyPreview := True;
  OnShow := @FormShown;
  OnClose := @FormClosing;
  OnKeyDown := @FormKeyDown;

  ClientWidth := DIP(1320);
  ClientHeight := DIP(840);
  Constraints.MinWidth := DIP(1024);
  Constraints.MinHeight := DIP(650);

  DataDir := IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) + 'data';
  FCore := TCoreManager.Create(ExtractFileDir(ParamStr(0)), DataDir);
  if not FCore.Initialize(FInitError) then
  begin
    FCore.AddLog('初始化失败：' + FInitError, lkError);
  end;
  FCore.AddLog(APP_NAME + ' v' + APP_VERSION + ' 已启动。', lkInfo);

  BuildUi;
  SetupTrayIcon;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 500;
  FTimer.Enabled := False;
  FTimer.OnTimer := @MainTimerTick;

  FAutoTimer := TTimer.Create(Self);
  FAutoTimer.Interval := 350;
  FAutoTimer.Enabled := False;
  FAutoTimer.OnTimer := @AutoTimerTick;

  FTaskTimer := TTimer.Create(Self);
  FTaskTimer.Interval := 80;
  FTaskTimer.Enabled := False;
  FTaskTimer.OnTimer := @TaskTimerTick;
end;

destructor TMainForm.Destroy;
begin
  if FProfileJob <> nil then
  begin
    FProfileJob.Cancel;
    FProfileJob.WaitFor;
    FreeAndNil(FProfileJob);
  end;
  FreeAndNil(FUpdateQueue);
  if FCore <> nil then
  begin
    FCore.CancelDelayTests;
    if FCore.Running then
      FCore.StopCore;
    FreeAndNil(FCore);
  end;
  if FTrayIcon <> nil then
    FreeAndNil(FTrayIcon);
  if FTrayMenu <> nil then
    FreeAndNil(FTrayMenu);
  inherited Destroy;
end;

procedure TMainForm.BuildUi;
var
  I: Integer;
begin
  FSidebar := TSidebar.Create(Self);
  FSidebar.Parent := Self;
  FSidebar.Align := alLeft;
  FSidebar.Width := DIP(232);
  FSidebar.OnNavigate := @SidebarNavigate;
  FSidebar.OnCoreClick := @HeaderCoreClick;

  FHost := TPanel.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.BevelOuter := bvNone;
  FHost.BorderStyle := bsNone;
  FHost.Color := COL_BG;

  FHeader := THeaderBar.Create(Self);
  FHeader.Parent := FHost;
  FHeader.Align := alTop;
  FHeader.Height := DIP(86);
  FHeader.OnCoreClick := @HeaderCoreClick;
  FHeader.OnProxyClick := @HeaderProxyClick;

  FPageArea := TPanel.Create(Self);
  FPageArea.Parent := FHost;
  FPageArea.Align := alClient;
  FPageArea.BevelOuter := bvNone;
  FPageArea.BorderStyle := bsNone;
  FPageArea.Color := COL_BG;

  FDashboard := TDashboardView.Create(Self);
  FDashboard.Parent := FPageArea;
  FDashboard.Align := alClient;
  FDashboard.AttachCore(FCore);
  FDashboard.OnCoreToggle := @HeaderCoreClick;
  FDashboard.OnModeChange := @DashboardModeChange;
  FDashboard.OnOpenProfiles := @DashboardOpenProfiles;
  FPages[0] := FDashboard;

  FProxies := TProxyView.Create(Self);
  FProxies.Parent := FPageArea;
  FProxies.Align := alClient;
  FProxies.AttachCore(FCore);
  FProxies.OnNotify := @Notify;
  FPages[1] := FProxies;

  FProfiles := TProfileView.Create(Self);
  FProfiles.Parent := FPageArea;
  FProfiles.Align := alClient;
  FProfiles.AttachCore(FCore);
  FProfiles.OnAction := @ProfileAction;
  FProfiles.OnAutoUpdate := @ProfileAutoUpdateChanged;
  FPages[2] := FProfiles;

  FConns := TConnectionsView.Create(Self);
  FConns.Parent := FPageArea;
  FConns.Align := alClient;
  FConns.AttachCore(FCore);
  FConns.OnNotify := @Notify;
  FPages[3] := FConns;

  FRules := TRuleView.Create(Self);
  FRules.Parent := FPageArea;
  FRules.Align := alClient;
  FRules.AttachCore(FCore);
  FPages[4] := FRules;

  FLogs := TLogsView.Create(Self);
  FLogs.Parent := FPageArea;
  FLogs.Align := alClient;
  FPages[5] := FLogs;

  FSettings := TSettingsView.Create(Self);
  FSettings.Parent := FPageArea;
  FSettings.Align := alClient;
  FSettings.OnSave := @SettingsSave;
  FSettings.OnReset := @SettingsReset;
  FSettings.OnOpenFolder := @SettingsOpenFolder;
  FPages[6] := FSettings;

  for I := 0 to 6 do
    FPages[I].Visible := (I = 0);

  FToast := TToastPanel.Create(Self);
  FToast.Parent := Self;
  FToast.Visible := False;

  FTaskPanel := TTaskPanel.Create(Self);
  FTaskPanel.Parent := Self;
  FTaskPanel.Visible := False;
  FTaskPanel.OnCancel := @TaskCancelClick;

  FSidebar.SetActive(0);
  ShowPage(0);
  UpdateChrome;
end;

procedure TMainForm.SetupTrayIcon;
var
  TrayHIcon: HICON;

  function AddTrayItem(const ACaption: string; AHandler: TNotifyEvent; ATag: Integer = 0): TMenuItem;
  begin
    Result := TMenuItem.Create(FTrayMenu);
    Result.Caption := ACaption;
    Result.Tag := ATag;
    if ACaption = '-' then
      Result.Enabled := False
    else
    begin
      Result.OnClick := AHandler;
      Result.AutoCheck := False;
    end;
    FTrayMenu.Items.Add(Result);
  end;

begin
  FTrayMenu := TPopupMenu.Create(Self);
  FTrayMenu.OnPopup := @TrayMenuPopup;

  AddTrayItem('显示', @TrayShowClick);
  AddTrayItem('-', nil);
  FTrayRule := AddTrayItem('规则', @TrayModeClick, 0);
  FTrayRule.RadioItem := True;
  FTrayGlobal := AddTrayItem('全局', @TrayModeClick, 1);
  FTrayGlobal.RadioItem := True;
  FTrayDirect := AddTrayItem('直连', @TrayModeClick, 2);
  FTrayDirect.RadioItem := True;
  AddTrayItem('-', nil);
  FTrayProxy := AddTrayItem('系统代理', @TrayProxyClick);
  AddTrayItem('-', nil);
  AddTrayItem('退出', @TrayExitClick);

  FTrayIcon := TTrayIcon.Create(Self);
  FTrayIcon.Hint := APP_NAME + ' - 桌面代理客户端';
  // The ICO uses PNG-compressed frames, which LCL's TIcon resource loader
  // does not support; let Windows load the icon from the resource instead.
  TrayHIcon := LoadImageW(HInstance, 'APPICON', IMAGE_ICON,
    GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0);
  if TrayHIcon <> 0 then
    FTrayIcon.Icon.Handle := TrayHIcon;
  FTrayIcon.PopupMenu := FTrayMenu;
  FTrayIcon.OnClick := @TrayShowClick;
  FTrayIcon.OnDblClick := @TrayShowClick;
  FTrayIcon.Visible := True;
  UpdateTrayMenu;
end;

procedure TMainForm.UpdateTrayMenu;
var
  Mode: string;
  CanChange, ProxyOn: Boolean;
begin
  if (FTrayIcon = nil) or (FTrayMenu = nil) or (FCore = nil) then Exit;
  Mode := LowerCase(Trim(FCore.Settings.Mode));
  CanChange := FCore.Running and (not FBusy);
  FTrayRule.Checked := Mode = 'rule';
  FTrayGlobal.Checked := Mode = 'global';
  FTrayDirect.Checked := Mode = 'direct';
  FTrayRule.Enabled := CanChange;
  FTrayGlobal.Enabled := CanChange;
  FTrayDirect.Enabled := CanChange;
  ProxyOn := FCore.Running and FCore.IsSystemProxyOn;
  FTrayProxy.Checked := ProxyOn;
  FTrayProxy.Enabled := CanChange;
end;

procedure TMainForm.TrayMenuPopup(Sender: TObject);
begin
  UpdateTrayMenu;
end;

procedure TMainForm.ShowMainWindow;
begin
  if not Visible then Show;
  if WindowState = wsMinimized then WindowState := wsNormal;
  BringToFront;
  SetForegroundWindow(Handle);
end;

procedure TMainForm.TrayShowClick(Sender: TObject);
begin
  ShowMainWindow;
end;

procedure TMainForm.TrayExitClick(Sender: TObject);
begin
  FExitRequested := True;
  Close;
end;

procedure TMainForm.TrayModeClick(Sender: TObject);
var
  Mode: string;
begin
  if FBusy or (Sender = nil) then Exit;
  case TMenuItem(Sender).Tag of
    1: Mode := 'global';
    2: Mode := 'direct';
  else
    Mode := 'rule';
  end;
  if not FCore.Running then
  begin
    ShowMainWindow;
    ShowToast('请先启动核心，再切换运行模式', lkWarn);
    UpdateTrayMenu;
    Exit;
  end;
  if LowerCase(Trim(FCore.Settings.Mode)) = Mode then
  begin
    UpdateTrayMenu;
    Exit;
  end;
  DashboardModeChange(Mode);
  UpdateTrayMenu;
end;

procedure TMainForm.TrayProxyClick(Sender: TObject);
var
  Err: string;
  S: TAppSettings;
  NewState: Boolean;
begin
  if FBusy then Exit;
  if not FCore.Running then
  begin
    ShowMainWindow;
    ShowToast('请先启动核心，再开启系统代理', lkWarn);
    UpdateTrayMenu;
    Exit;
  end;
  NewState := not FCore.IsSystemProxyOn;
  if FCore.SetSystemProxy(NewState, Err) then
  begin
    S := FCore.Settings;
    S.SystemProxy := NewState;
    FCore.Settings := S;
    FCore.SaveSettings;
    UpdateChrome;
    UpdateTrayMenu;
    if NewState then
      ShowToast('系统代理已开启 · 127.0.0.1:' + IntToStr(S.MixedPort), lkSuccess)
    else
      ShowToast('系统代理已关闭', lkInfo);
  end
  else
  begin
    ShowMainWindow;
    ShowToast(Err, lkError);
    UpdateTrayMenu;
  end;
end;

procedure TMainForm.FormShown(Sender: TObject);
var
  BigIcon, SmallIcon: HICON;
begin
  if FShown then Exit;
  FShown := True;
  BigIcon := LoadImageW(HInstance, 'APPICON', IMAGE_ICON,
    GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), 0);
  if BigIcon <> 0 then
    SendMessageW(Handle, $0080, 1, LPARAM(BigIcon)); // WM_SETICON, ICON_BIG
  SmallIcon := LoadImageW(HInstance, 'APPICON', IMAGE_ICON,
    GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0);
  if SmallIcon <> 0 then
    SendMessageW(Handle, $0080, 0, LPARAM(SmallIcon)); // WM_SETICON, ICON_SMALL
  FTimer.Enabled := True;
  FAutoTimer.Enabled := True;
  if FInitError <> '' then
  begin
    MsgDlg(Self, '初始化失败', FInitError, lkError);
    FInitError := '';
    ShowPage(5);
  end;
end;

procedure TMainForm.FormClosing(Sender: TObject; var AAction: TCloseAction);
var
  Err: string;
  S: TAppSettings;
begin
  if not FExitRequested then
  begin
    // Closing the window keeps the core and tray icon running in background.
    AAction := caNone;
    Hide;
    Exit;
  end;
  if FClosing then Exit;
  FClosing := True;
  FTimer.Enabled := False;
  FAutoTimer.Enabled := False;
  if FUpdateQueue <> nil then FUpdateQueue.Clear;
  if FTaskTimer <> nil then FTaskTimer.Enabled := False;
  if FTaskPanel <> nil then FTaskPanel.HideTask;
  if FProfileJob <> nil then
  begin
    FProfileJob.Cancel;
    FProfileJob.WaitFor;
    FreeAndNil(FProfileJob);
  end;
  FCore.CancelDelayTests;
  if FCore.IsSystemProxyOn then
    FCore.SetSystemProxy(False, Err);
  if FCore.Running then
    FCore.StopCore;
  S := FCore.Settings;
  if S.SystemProxy then
  begin
    S.SystemProxy := False;
    FCore.Settings := S;
    FCore.SaveSettings;
  end;
  if FTrayIcon <> nil then
    FTrayIcon.Visible := False;
end;

procedure TMainForm.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  // reserved for global shortcuts
end;

procedure TMainForm.ShowToast(const Msg: string; Kind: TLogKind);
begin
  if FClosing then Exit;
  FToast.ShowToast(Msg, Kind);
  FToastUntil := GetTickCount64 + 3400;
  FCore.AddLog(Msg, Kind);
end;

procedure TMainForm.Notify(const Msg: string; Kind: TLogKind);
begin
  ShowToast(Msg, Kind);
end;

procedure TMainForm.UpdateChrome;
var
  Run, Proxy: Boolean;
  Ver: string;
begin
  Run := FCore.Running;
  if Run and (FCore.Version <> '') then Ver := FCore.Version else Ver := FCore.BinaryVersion;
  Proxy := Run and FCore.IsSystemProxyOn;
  FSidebar.SetCoreState(Run);
  FSidebar.SetVersion(Ver);
  FHeader.SetState(Run, Proxy, FBusy);
  UpdateTrayMenu;
end;

procedure TMainForm.UpdateSettingsInfo;
var
  Ver: string;
begin
  if FCore.Running and (FCore.Version <> '') then Ver := FCore.Version else Ver := FCore.BinaryVersion;
  FSettings.SetCoreInfo(FCore.Running, Ver, FCore.CorePath, FCore.DataDir);
end;

procedure TMainForm.ShowPage(Index: Integer);
var
  I: Integer;
  Err: string;
begin
  if (Index < 0) or (Index > 6) then Exit;
  FCurrentPage := Index;
  for I := 0 to 6 do
    FPages[I].Visible := (I = Index);
  FSidebar.SetActive(Index);
  FHeader.SetPage(PageTitles[Index], PageSubtitles[Index]);
  case Index of
    0:
      begin
        if FCore.Running then FDashboard.SetLive(FSnapshot, FUpRate, FDownRate);
        FDashboard.Invalidate;
      end;
    1:
      begin
        if FCore.Running then
        begin
          if not FProxies.Reload(Err) then ShowToast('加载代理失败：' + Err, lkError);
        end
        else
          FProxies.Clear;
      end;
    2:
      FProfiles.Reload;
    3:
      begin
        if FCore.Running then FConns.SetSnapshot(FSnapshot) else FConns.Clear;
      end;
    4:
      begin
        if FCore.Running then
        begin
          if not FRules.Reload(Err) then FCore.AddLog('加载规则失败：' + Err, lkWarn);
        end
        else
          FRules.Clear;
      end;
    6:
      begin
        FSettings.LoadFromSettings(FCore.Settings);
        UpdateSettingsInfo;
      end;
  end;
end;

procedure TMainForm.SidebarNavigate(Sender: TObject);
begin
  ShowPage(FSidebar.ActiveIndex);
end;

procedure TMainForm.RefreshAfterCoreChange;
var
  Err: string;
  S: TAppSettings;
begin
  FillChar(FSnapshot, SizeOf(FSnapshot), 0);
  FHasPrevTotals := False;
  FLastConnPoll := 0;
  FUpRate := 0;
  FDownRate := 0;
  FDashboard.ResetLive;
  FConns.Clear;
  FProxies.Clear;
  FRules.Clear;
  if (not FCore.Running) and FCore.IsSystemProxyOn then
    FCore.SetSystemProxy(False, Err);
  if FCore.Running then
  begin
    FProxies.Reload(Err);
    FRules.Reload(Err);
  end;
  S := FCore.Settings;
  S.SystemProxy := FCore.Running and FCore.IsSystemProxyOn;
  FCore.Settings := S;
  FCore.SaveSettings;
  UpdateChrome;
  if FCurrentPage = 0 then FDashboard.Invalidate;
end;

procedure TMainForm.DoStartCore(AAuto: Boolean);
var
  Err, PErr: string;
  S: TAppSettings;
  WasProxy: Boolean;
begin
  if FBusy or FCore.Running then Exit;
  if FCore.CorePath = '' then
  begin
    MsgDlg(Self, '无法启动核心', '未找到 Concord 核心文件。' + #10#10 +
      '请确认程序目录下存在 core\concord.exe 与 core\concord_tsnet.dll，或将 concord-*.zip 发行包放在程序目录中。', lkError);
    Exit;
  end;
  FBusy := True;
  Screen.Cursor := crHourGlass;
  UpdateChrome;
  try
    if FCore.StartCore(Err) then
    begin
      WasProxy := FCore.IsSystemProxyOn;
      S := FCore.Settings;
      if S.AutoSystemProxy and not WasProxy then
      begin
        if FCore.SetSystemProxy(True, PErr) then
        begin
          // SetSystemProxy stores the previous Windows proxy config in FCore.Settings,
          // so re-read the settings before toggling the desired state.
          S := FCore.Settings;
          S.SystemProxy := True;
          WasProxy := True;
        end
        else
          ShowToast('自动开启系统代理失败：' + PErr, lkWarn);
      end
      else
        S.SystemProxy := WasProxy;
      FCore.Settings := S;
      FCore.SaveSettings;

      FSnapshot.UpTotal := 0;
      FSnapshot.DownTotal := 0;
      FSnapshot.Memory := 0;
      SetLength(FSnapshot.Items, 0);
      FHasPrevTotals := False;
      FLastConnPoll := 0;
      FUpRate := 0;
      FDownRate := 0;
      if Assigned(FProxies) then FProxies.Reload(PErr);
      if Assigned(FRules) then FRules.Reload(PErr);
      FHasPrevTotals := False;
      FCore.AddLog('系统代理：' + BoolToStr(WasProxy, '已开启', '未开启'), lkInfo);
    end
    else
    begin
      FBusy := False;
      UpdateChrome;
      ShowToast('核心启动失败', lkError);
      MsgDlg(Self, '核心启动失败', Err, lkError);
      ShowPage(5);
      Exit;
    end;
  finally
    FBusy := False;
    Screen.Cursor := crDefault;
    UpdateChrome;
  end;
  if not AAuto then
    ShowToast('核心已启动 · Concord ' + FCore.Version, lkSuccess);
  if FCurrentPage = 0 then FDashboard.Invalidate;
  AutoRefreshSubscription;
end;

procedure TMainForm.DoStopCore;
var
  Err, PErr: string;
  S: TAppSettings;
begin
  if FBusy or not FCore.Running then Exit;
  FPendingAutoTest := False;
  FBusy := True;
  Screen.Cursor := crHourGlass;
  UpdateChrome;
  try
    if FCore.IsSystemProxyOn then
      if not FCore.SetSystemProxy(False, PErr) then
        ShowToast(PErr, lkWarn);
    S := FCore.Settings;
    S.SystemProxy := False;
    FCore.Settings := S;
    FCore.SaveSettings;
    FCore.CancelDelayTests;
    FProxies.FinishTesting;
    FCore.StopCore;
    FillChar(FSnapshot, SizeOf(FSnapshot), 0);
    FHasPrevTotals := False;
    FLastConnPoll := 0;
    FUpRate := 0;
    FDownRate := 0;
    FDashboard.ResetLive;
    FConns.Clear;
    FProxies.Clear;
    FRules.Clear;
    ShowToast('核心已停止，系统代理已关闭', lkInfo);
  finally
    FBusy := False;
    Screen.Cursor := crDefault;
    UpdateChrome;
  end;
end;

procedure TMainForm.HeaderCoreClick(Sender: TObject);
begin
  if FBusy then Exit;
  if FCore.Running then DoStopCore else DoStartCore(False);
end;

procedure TMainForm.HeaderProxyClick(Sender: TObject);
var
  S: TAppSettings;
  Err: string;
  NewState: Boolean;
begin
  if FBusy then Exit;
  if not FCore.Running then
  begin
    ShowToast('请先启动核心，再开启系统代理', lkWarn);
    Exit;
  end;
  NewState := not FCore.IsSystemProxyOn;
  if FCore.SetSystemProxy(NewState, Err) then
  begin
    S := FCore.Settings;
    S.SystemProxy := NewState;
    FCore.Settings := S;
    FCore.SaveSettings;
    UpdateChrome;
    if NewState then
      ShowToast('系统代理已开启 · 127.0.0.1:' + IntToStr(S.MixedPort), lkSuccess)
    else
      ShowToast('系统代理已关闭', lkInfo);
  end
  else
    ShowToast(Err, lkError);
end;

procedure TMainForm.DashboardModeChange(const Mode: string);
var
  Err: string;
begin
  if FBusy then Exit;
  if not FCore.Running then
  begin
    ShowToast('请先启动核心，再切换运行模式', lkWarn);
    Exit;
  end;
  if Mode = FCore.Settings.Mode then Exit;
  if FCore.SetMode(Mode, Err) then
  begin
    if Mode = 'global' then
      ShowToast('已切换到全局模式，请在「代理」页选择 GLOBAL 节点', lkInfo)
    else
      ShowToast('已切换到' + ModeDisplay(Mode), lkSuccess);
    if FCurrentPage = 1 then FProxies.Reload(Err);
    FDashboard.Invalidate;
    UpdateChrome;
  end
  else
    ShowToast(Err, lkError);
end;

procedure TMainForm.DashboardOpenProfiles(Sender: TObject);
begin
  ShowPage(2);
end;

procedure TMainForm.AutoTimerTick(Sender: TObject);
begin
  FAutoTimer.Enabled := False;
  if FClosing then Exit;
  if FInitError <> '' then Exit;
  if FCore.Settings.AutoStartCore and (FCore.CorePath <> '') then
    DoStartCore(True);
end;

procedure TMainForm.HandleUnexpectedExit;
var
  Err, PErr: string;
  S: TAppSettings;
begin
  FPendingAutoTest := False;
  if FCore.IsSystemProxyOn then FCore.SetSystemProxy(False, PErr);
  S := FCore.Settings;
  S.SystemProxy := False;
  FCore.Settings := S;
  FCore.SaveSettings;
  FCore.CancelDelayTests;
  FProxies.FinishTesting;
  FillChar(FSnapshot, SizeOf(FSnapshot), 0);
  FHasPrevTotals := False;
  FLastConnPoll := 0;
  FUpRate := 0;
  FDownRate := 0;
  FDashboard.ResetLive;
  FConns.Clear;
  FProxies.Clear;
  FRules.Clear;
  UpdateChrome;
  Err := '核心进程已意外退出，请查看「日志」页了解原因。';
  ShowToast(Err, lkError);
end;

procedure TMainForm.MainTimerTick(Sender: TObject);
var
  Lines: TLogLineArray;
  I: Integer;
  E, N: string;
  D: Integer;
  OK, ActualProxy: Boolean;
  NewSnap: TConnSnapshot;
  NowTick: QWord;
  Dt: Double;
  NewUp, NewDown: Double;
  S: TAppSettings;
begin
  if FClosing then Exit;
  Inc(FTickCount);

  // drain logs
  Lines := FCore.DrainLogs;
  for I := 0 to High(Lines) do
    FLogs.AppendLog(Lines[I]);

  if FToast.Visible and (GetTickCount64 >= FToastUntil) then
    FToast.Visible := False;

  if FBusy then Exit;

  // 定时自动更新订阅
  if (FProfileJob = nil) and (FUpdateQueue <> nil) then
  begin
    if FUpdateQueue.Count > 0 then
      StartNextQueuedUpdate
    else if FCore.Settings.AutoUpdateSub and (FCore.CorePath <> '') then
    begin
      if FNextAutoUpdate = 0 then
        FNextAutoUpdate := GetTickCount64 + QWord(FCore.Settings.AutoUpdateMinutes) * 60000;
      if GetTickCount64 >= FNextAutoUpdate then
      begin
        FNextAutoUpdate := GetTickCount64 + QWord(FCore.Settings.AutoUpdateMinutes) * 60000;
        EnqueueAutoUpdates;
        StartNextQueuedUpdate;
      end;
    end;
  end;

  if FCore.Running then
  begin
    if not FCore.CheckAlive then
    begin
      HandleUnexpectedExit;
      Exit;
    end;

    ActualProxy := FCore.IsSystemProxyOn;
    if FCore.Settings.SystemProxy <> ActualProxy then
    begin
      S := FCore.Settings;
      S.SystemProxy := ActualProxy;
      FCore.Settings := S;
      FCore.SaveSettings;
      UpdateChrome;
      if FCurrentPage = 0 then FDashboard.Invalidate;
    end;

    // connections polling (~1s)
    if (FLastConnPoll = 0) or (GetTickCount64 - FLastConnPoll >= 850) then
    begin
      if FCore.FetchConnections(NewSnap, E) then
      begin
        NowTick := GetTickCount64;
        Dt := (NowTick - FLastConnPoll) / 1000.0;
        if Dt < 0.2 then Dt := 0.25;
        NewUp := 0;
        NewDown := 0;
        if FHasPrevTotals and (FLastConnPoll > 0) then
        begin
          NewUp := (NewSnap.UpTotal - FPrevUp) / Dt;
          NewDown := (NewSnap.DownTotal - FPrevDown) / Dt;
          if NewUp < 0 then NewUp := 0;
          if NewDown < 0 then NewDown := 0;
        end;
        FPrevUp := NewSnap.UpTotal;
        FPrevDown := NewSnap.DownTotal;
        FHasPrevTotals := True;
        FLastConnPoll := NowTick;
        FUpRate := NewUp;
        FDownRate := NewDown;
        FSnapshot := NewSnap;
        FDashboard.SetLive(FSnapshot, FUpRate, FDownRate);
        FDashboard.PushSample(FUpRate, FDownRate);
        if FCurrentPage = 3 then FConns.SetSnapshot(FSnapshot);
      end;
    end;

    // latency results
    while FCore.TakeDelayResult(N, D, OK) do
      FProxies.ApplyDelayResult(N, D, OK);
    if not FCore.DelayTesting then
      FProxies.FinishTesting;
    if FPendingAutoTest and (not FCore.DelayTesting) then
    begin
      FPendingAutoTest := False;
      FProxies.TestAll;
    end;

    // periodic rules refresh when visible
    if (FCurrentPage = 4) and ((FTickCount mod 8) = 0) then
    begin
      FRules.Reload(E);
    end;

    if FCurrentPage = 0 then FDashboard.Invalidate;
  end
  else
  begin
    FPendingAutoTest := False;
    if (FTickCount mod 2) = 0 then
    begin
      FDashboard.PushSample(0, 0);
      if FHasPrevTotals then
      begin
        FHasPrevTotals := False;
      end;
      if FCurrentPage = 0 then FDashboard.Invalidate;
    end;
  end;
end;

{ ---------------- Profiles ---------------- }

function TMainForm.ApplyValidation(const YAML: string; out CleanMsg: string): Boolean;
var
  OutTxt: string;
begin
  CleanMsg := '';
  if FCore.CorePath = '' then
  begin
    CleanMsg := '未找到 Concord 核心，无法校验配置。';
    Exit(False);
  end;
  Result := FCore.TestProfileYaml(YAML, OutTxt);
  if not Result then
    CleanMsg := CleanCoreOutput(OutTxt);
  if CleanMsg = '' then
    CleanMsg := '配置校验失败。';
end;

function TMainForm.UseProfile(const Id: string; AShowError: Boolean): Boolean;
var
  S: TAppSettings;
  Err, PErr: string;
  Pr: TProfile;
  WasProxy: Boolean;
begin
  Result := False;
  if not FCore.Profiles.Find(Id, Pr) then Exit;
  S := FCore.Settings;
  if S.ActiveProfileId = Id then
  begin
    // still reload views
    if FCore.Running then FProxies.Reload(Err);
    Exit(True);
  end;
  S.ActiveProfileId := Id;
  FCore.Settings := S;
  FCore.SaveSettings;
  if FCore.Running then
  begin
    WasProxy := FCore.IsSystemProxyOn;
    Screen.Cursor := crHourGlass;
    try
      if FCore.RestartCore(Err) then
      begin
        if WasProxy and not FCore.IsSystemProxyOn then
          FCore.SetSystemProxy(True, PErr);
        RefreshAfterCoreChange;
        ShowToast('已切换到配置「' + Pr.Name + '」并重启核心', lkSuccess);
        Result := True;
      end
      else
      begin
        if FCore.IsSystemProxyOn then FCore.SetSystemProxy(False, PErr);
        RefreshAfterCoreChange;
        ShowToast('切换配置后核心启动失败', lkError);
        if AShowError then
          MsgDlg(Self, '核心启动失败', Err, lkError);
        ShowPage(5);
      end;
    finally
      Screen.Cursor := crDefault;
    end;
  end
  else
  begin
    S := FCore.Settings;
    S.SystemProxy := False;
    FCore.Settings := S;
    FCore.SaveSettings;
    FProxies.Clear;
    FRules.Clear;
    FConns.Clear;
    FillChar(FSnapshot, SizeOf(FSnapshot), 0);
    FHasPrevTotals := False;
    FDashboard.ResetLive;
    FDashboard.Invalidate;
    FProfiles.Reload;
    ShowToast('已启用配置「' + Pr.Name + '」', lkSuccess);
    Result := True;
  end;
end;

function TMainForm.SaveProfileYaml(const Id, YAML: string; out Err: string): Boolean;
var
  P: TProfile;
  WasActive, WasProxy: Boolean;
  S: TAppSettings;
begin
  Result := False;
  Err := '';
  if not FCore.Profiles.Find(Id, P) then
  begin
    Err := '找不到该配置。';
    Exit;
  end;
  WasActive := FCore.Settings.ActiveProfileId = Id;
  WasProxy := FCore.Running and FCore.IsSystemProxyOn;
  if not FCore.Profiles.UpdateYaml(Id, YAML, Err) then Exit;
  FProfiles.Reload;
  if WasActive and FCore.Running then
  begin
    if FCore.RestartCore(Err) then
    begin
      if WasProxy and not FCore.IsSystemProxyOn then
        FCore.SetSystemProxy(True, Err);
      RefreshAfterCoreChange;
      Result := True;
    end
    else
    begin
      if FCore.IsSystemProxyOn then FCore.SetSystemProxy(False, Err);
      RefreshAfterCoreChange;
      Err := Err;
      Result := False;
    end;
  end
  else
  begin
    Result := True;
    if WasActive then FDashboard.Invalidate;
  end;
end;

procedure TMainForm.ImportFile;
var
  Dlg: TOpenDialog;
  Yaml, Err, Base, Clean: string;
  P: TProfile;
  Fn: string;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := '导入 Clash / Concord 配置文件';
    Dlg.Filter := 'Clash / Concord 配置 (*.yaml;*.yml)|*.yaml;*.yml|所有文件 (*.*)|*.*';
    Dlg.Options := [ofFileMustExist, ofEnableSizing];
    if not Dlg.Execute then Exit;
    Fn := Dlg.FileName;
  finally
    Dlg.Free;
  end;
  if not ReadFileText(Fn, Yaml) then
  begin
    MsgDlg(Self, '导入失败', '无法读取文件：' + Fn, lkError);
    Exit;
  end;
  Screen.Cursor := crHourGlass;
  try
    if not ApplyValidation(Yaml, Clean) then
    begin
      MsgDlg(Self, '配置校验失败', Clean, lkError);
      Exit;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
  Base := ChangeFileExt(ExtractFileName(Fn), '');
  if Trim(Base) = '' then Base := '导入配置';
  Base := UniqueProfileName(FCore, Base);
  if not FCore.Profiles.AddProfile(Base, Yaml, '', P, Err) then
  begin
    MsgDlg(Self, '导入失败', Err, lkError);
    Exit;
  end;
  FProfiles.Reload;
  if UseProfile(P.Id) and (not FCore.Running) then
    ShowToast('已导入配置「' + P.Name + '」', lkSuccess);
end;

procedure TMainForm.ImportUrl;
var
  Url, ProfName: string;
  DoActivate: Boolean;
begin
  if not UrlImportDlg(Self, Url, ProfName, DoActivate) then Exit;
  StartUrlImportJob(Url, ProfName, DoActivate);
end;

procedure TMainForm.NewProfile;
var
  Yaml, EditedYaml, Clean, Err, ProfName: string;
  P: TProfile;
begin
  Yaml := DefaultConfigYaml;
  repeat
    if not ProfileEditorDlg(Self, '新建配置', Yaml, EditedYaml) then Exit;
    Yaml := EditedYaml;
    Screen.Cursor := crHourGlass;
    try
      if ApplyValidation(Yaml, Clean) then Break;
    finally
      Screen.Cursor := crDefault;
    end;
    MsgDlg(Self, '配置校验失败', Clean + #10#10 + '请修改后重新保存。', lkError);
  until False;

  ProfName := UniqueProfileName(FCore, '新建配置');
  if not FCore.Profiles.AddProfile(ProfName, Yaml, '', P, Err) then
  begin
    MsgDlg(Self, '创建失败', Err, lkError);
    Exit;
  end;
  FProfiles.Reload;
  if UseProfile(P.Id) and (not FCore.Running) then
    ShowToast('已创建配置「' + P.Name + '」', lkSuccess);
end;

procedure TMainForm.EditProfile(const Id: string);
var
  Yaml, EditedYaml, Clean, Err, NewYaml: string;
  Pr: TProfile;
begin
  if not FCore.Profiles.Find(Id, Pr) then Exit;
  if not FCore.Profiles.GetYaml(Id, Yaml) then
  begin
    MsgDlg(Self, '无法编辑', '无法读取配置文件。', lkError);
    Exit;
  end;
  NewYaml := Yaml;
  repeat
    if not ProfileEditorDlg(Self, Pr.Name, NewYaml, EditedYaml) then Exit;
    NewYaml := EditedYaml;
    Screen.Cursor := crHourGlass;
    try
      if ApplyValidation(NewYaml, Clean) then Break;
    finally
      Screen.Cursor := crDefault;
    end;
    MsgDlg(Self, '配置校验失败', Clean + #10#10 + '请修改后重新保存。', lkError);
  until False;

  Screen.Cursor := crHourGlass;
  try
    if not SaveProfileYaml(Id, NewYaml, Err) then
    begin
      MsgDlg(Self, '应用配置失败', Err, lkError);
      ShowPage(5);
      Exit;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
  FProfiles.Reload;
  ShowToast('配置「' + Pr.Name + '」已保存', lkSuccess);
end;

procedure TMainForm.UpdateProfile(const Id: string);
var
  Pr: TProfile;
begin
  if not FCore.Profiles.Find(Id, Pr) then Exit;
  if Pr.Url = '' then
  begin
    ShowToast('该配置为本地文件，没有订阅链接', lkWarn);
    Exit;
  end;
  StartUrlUpdateJob(Pr);
end;

procedure TMainForm.DeleteProfile(const Id: string);
var
  Pr, NewActive: TProfile;
  Err: string;
  S: TAppSettings;
  WasProxy: Boolean;
begin
  if not FCore.Profiles.Find(Id, Pr) then Exit;
  if FCore.Profiles.Count <= 1 then
  begin
    MsgDlg(Self, '无法删除', '至少需要保留一个配置文件。', lkWarn);
    Exit;
  end;
  if not ConfirmDlg(Self, '删除配置', '确定要删除配置「' + Pr.Name + '」吗？此操作不可恢复。', '删除', '取消', True) then Exit;
  WasProxy := FCore.Running and FCore.IsSystemProxyOn;
  if not FCore.Profiles.DeleteProfile(Id, Err) then
  begin
    MsgDlg(Self, '删除失败', Err, lkError);
    Exit;
  end;
  if FCore.Settings.ActiveProfileId = Id then
  begin
    S := FCore.Settings;
    if FCore.Profiles.ActiveProfile('', NewActive) then
      S.ActiveProfileId := NewActive.Id;
    FCore.Settings := S;
    FCore.SaveSettings;
    if FCore.Running then
    begin
      Screen.Cursor := crHourGlass;
      try
        if FCore.RestartCore(Err) then
        begin
          if WasProxy and not FCore.IsSystemProxyOn then
            FCore.SetSystemProxy(True, Err);
          ShowToast('配置已删除，已切换到「' + NewActive.Name + '」', lkSuccess);
        end
        else
        begin
          if FCore.IsSystemProxyOn then FCore.SetSystemProxy(False, Err);
          ShowToast('配置已删除，但核心启动失败', lkError);
          MsgDlg(Self, '核心启动失败', Err, lkError);
          ShowPage(5);
        end;
      finally
        Screen.Cursor := crDefault;
      end;
    end
    else
      ShowToast('配置已删除，当前配置切换为「' + NewActive.Name + '」', lkSuccess);
    RefreshAfterCoreChange;
  end
  else
    ShowToast('配置「' + Pr.Name + '」已删除', lkSuccess);
  FProfiles.Reload;
  if FCurrentPage = 2 then FProfiles.Invalidate;
end;

procedure TMainForm.ProfileAction(AAction: Integer; const ProfileId: string);
begin
  if FBusy then Exit;
  if (FProfileJob <> nil) and (AAction in [1, 2, 3, 11, 12, 13]) then
  begin
    ShowToast('订阅任务进行中，请等待完成或点击右下角「取消」', lkWarn);
    Exit;
  end;
  case AAction of
    1: ImportFile;
    2: ImportUrl;
    3: NewProfile;
    10: if ProfileId <> '' then UseProfile(ProfileId);
    11: if ProfileId <> '' then EditProfile(ProfileId);
    12: if ProfileId <> '' then UpdateProfile(ProfileId);
    13: if ProfileId <> '' then DeleteProfile(ProfileId);
  end;
end;


{ ---------------- Background subscription jobs ---------------- }

procedure TMainForm.StartUrlImportJob(const Url, AName: string; AActivate: Boolean);
var
  TempFile, Nm: string;
  ProxyPort: Integer;
begin
  if FProfileJob <> nil then
  begin
    ShowToast('已有订阅任务正在执行，请等待完成或取消', lkWarn);
    Exit;
  end;
  if FCore.CorePath = '' then
  begin
    MsgDlg(Self, '无法导入订阅', '未找到 Concord 核心，无法校验配置。', lkError);
    Exit;
  end;
  ForceDirectories(IncludeTrailingPathDelimiter(FCore.DataDir) + 'temp');
  TempFile := IncludeTrailingPathDelimiter(FCore.DataDir) + 'temp\download_' +
    IntToHex(GetTickCount64, 8) + IntToHex(Random(65535), 4) + '.yaml';

  Nm := Trim(AName);
  if Nm = '' then Nm := GuessNameFromUrl(Url);
  FJobKind := pjkImportUrl;
  FJobUrl := Url;
  FJobName := Nm;
  FJobActivate := AActivate;
  FJobProfileId := '';
  FJobProfileName := '';
  FJobCancelling := False;
  FJobStartTick := GetTickCount64;
  if FCore.Running then ProxyPort := FCore.Settings.MixedPort else ProxyPort := 0;
  FProfileJob := TProfileJob.Create(Url, TempFile, FCore.CorePath, FCore.WorkDir,
    ProxyPort, FCore.Settings.SubscriptionUA);
  FProfileJob.Start;
  FTaskPanel.ShowTask('导入订阅', '准备任务…');
  FTaskTimer.Enabled := True;
end;

procedure TMainForm.StartUrlUpdateJob(const Pr: TProfile);
var
  TempFile: string;
  ProxyPort: Integer;
begin
  if FProfileJob <> nil then
  begin
    ShowToast('已有订阅任务正在执行，请等待完成或取消', lkWarn);
    Exit;
  end;
  if FCore.CorePath = '' then
  begin
    MsgDlg(Self, '无法更新订阅', '未找到 Concord 核心，无法校验配置。', lkError);
    Exit;
  end;
  ForceDirectories(IncludeTrailingPathDelimiter(FCore.DataDir) + 'temp');
  TempFile := IncludeTrailingPathDelimiter(FCore.DataDir) + 'temp\download_' +
    IntToHex(GetTickCount64, 8) + IntToHex(Random(65535), 4) + '.yaml';

  FJobKind := pjkUpdate;
  FJobUrl := Pr.Url;
  FJobName := '';
  FJobActivate := False;
  FJobProfileId := Pr.Id;
  FJobProfileName := Pr.Name;
  FJobCancelling := False;
  FJobStartTick := GetTickCount64;
  if FCore.Running then ProxyPort := FCore.Settings.MixedPort else ProxyPort := 0;
  FProfileJob := TProfileJob.Create(Pr.Url, TempFile, FCore.CorePath, FCore.WorkDir,
    ProxyPort, FCore.Settings.SubscriptionUA);
  FProfileJob.Start;
  FTaskPanel.ShowTask('更新订阅 · ' + CleanDisplayName(Pr.Name), '准备任务…');
  FTaskTimer.Enabled := True;
end;

procedure TMainForm.AutoRefreshSubscription;
var
  P: TProfile;
begin
  if not FCore.Running then Exit;
  if FProfileJob <> nil then Exit;
  if not FCore.Profiles.ActiveProfile(FCore.Settings.ActiveProfileId, P) then Exit;
  if P.Url = '' then Exit;
  FCore.AddLog('核心已启动，正在自动刷新订阅「' + CleanDisplayName(P.Name) + '」', lkInfo);
  StartUrlUpdateJob(P);
end;

procedure TMainForm.EnqueueAutoUpdates;
var
  I: Integer;
  Pr: TProfile;
  ActiveId: string;
begin
  if FUpdateQueue = nil then Exit;
  FUpdateQueue.Clear;
  if FCore.CorePath = '' then Exit;
  ActiveId := FCore.Settings.ActiveProfileId;
  if FCore.Profiles.ActiveProfile(ActiveId, Pr) and (Pr.Url <> '') then
    FUpdateQueue.Add(Pr.Id);
  for I := 0 to FCore.Profiles.Count - 1 do
  begin
    Pr := FCore.Profiles.Item(I);
    if (Pr.Url <> '') and (FUpdateQueue.IndexOf(Pr.Id) < 0) then
      FUpdateQueue.Add(Pr.Id);
  end;
  if FUpdateQueue.Count > 0 then
    FCore.AddLog(Format('自动更新订阅：开始刷新 %d 个远程订阅', [FUpdateQueue.Count]), lkInfo);
end;

procedure TMainForm.StartNextQueuedUpdate;
var
  Id: string;
  Pr: TProfile;
begin
  if (FUpdateQueue = nil) or (FProfileJob <> nil) or FBusy or FClosing then Exit;
  while FUpdateQueue.Count > 0 do
  begin
    Id := FUpdateQueue.Strings[0];
    FUpdateQueue.Delete(0);
    if FCore.Profiles.Find(Id, Pr) and (Pr.Url <> '') then
    begin
      StartUrlUpdateJob(Pr);
      Exit;
    end;
  end;
end;

procedure TMainForm.ProfileAutoUpdateChanged(AutoOn: Boolean; AMinutes: Integer);
var
  S, Old: TAppSettings;
begin
  if (AMinutes < AUTO_UPDATE_MIN_MINUTES) or (AMinutes > AUTO_UPDATE_MAX_MINUTES) then
  begin
    ShowToast(Format('自动更新间隔需为 %d–%d 分钟', [AUTO_UPDATE_MIN_MINUTES, AUTO_UPDATE_MAX_MINUTES]), lkWarn);
    FProfiles.RefreshAutoUpdate;
    Exit;
  end;
  Old := FCore.Settings;
  S := Old;
  S.AutoUpdateSub := AutoOn;
  S.AutoUpdateMinutes := AMinutes;
  FCore.Settings := S;
  FCore.SaveSettings;
  if not AutoOn then
    FUpdateQueue.Clear;
  FNextAutoUpdate := GetTickCount64 + QWord(AMinutes) * 60000;
  FProfiles.RefreshAutoUpdate;
  if AutoOn <> Old.AutoUpdateSub then
  begin
    if AutoOn then
      ShowToast('已开启自动更新订阅 · 每 ' + FormatMinuteSpan(AMinutes) + ' 刷新全部远程订阅', lkSuccess)
    else
      ShowToast('已关闭自动更新订阅', lkInfo);
  end
  else if AMinutes <> Old.AutoUpdateMinutes then
    ShowToast('自动更新间隔已改为 ' + FormatMinuteSpan(AMinutes), lkSuccess);
end;

procedure TMainForm.QueueAutoDelayTest;
begin
  if not FCore.Running then Exit;
  FPendingAutoTest := True;
  FCore.AddLog('订阅已刷新，准备自动测速全部节点。', lkInfo);
end;

procedure TMainForm.TaskCancelClick(Sender: TObject);
begin
  if FProfileJob = nil then Exit;
  FJobCancelling := True;
  if FUpdateQueue <> nil then FUpdateQueue.Clear;
  FProfileJob.Cancel;
  FTaskPanel.UpdateTask('正在取消任务…', (GetTickCount64 - FJobStartTick) div 1000, True);
end;

procedure TMainForm.TaskTimerTick(Sender: TObject);
var
  Done, Cancelled: Boolean;
  Stage: TProfileJobStage;
  Detail, Err, StageTxt: string;
begin
  if FClosing then Exit;
  if FProfileJob = nil then
  begin
    FTaskTimer.Enabled := False;
    FTaskPanel.HideTask;
    Exit;
  end;

  Done := FProfileJob.GetState(Stage, Detail, Err, Cancelled);

  if Done then
  begin
    if FBusy then
    begin
      FTaskPanel.UpdateTask('任务完成，正在应用结果…', (GetTickCount64 - FJobStartTick) div 1000, False);
      FTaskPanel.Tick;
      Exit;
    end;
    FinalizeProfileJob;
    Exit;
  end;

  if FJobCancelling then
    StageTxt := '正在取消任务…'
  else if Cancelled then
    StageTxt := '已取消'
  else
    case Stage of
      pjsPrepare: StageTxt := '准备任务…';
      pjsDownloading: StageTxt := '正在下载订阅配置，界面可继续使用…';
      pjsReading: StageTxt := '正在读取配置文件…';
      pjsValidating: StageTxt := '正在校验配置（concord -t）…';
    else
      StageTxt := Detail;
    end;
  FTaskPanel.UpdateTask(StageTxt, (GetTickCount64 - FJobStartTick) div 1000, FJobCancelling);
  FTaskPanel.Tick;
end;

procedure TMainForm.FinalizeProfileJob;
var
  Job: TProfileJob;
  Kind: TProfileJobKind;
  Url, ProfName, ProfileId, ProfileName, Detail, Err, YAML, AddErr: string;
  DoActivate, TrValid: Boolean;
  Stage: TProfileJobStage;
  Cancelled: Boolean;
  TrUp, TrDn, TrTotal, TrExpire: Int64;
  P: TProfile;
begin
  Job := FProfileJob;
  FProfileJob := nil;
  FTaskTimer.Enabled := False;
  FTaskPanel.HideTask;
  Kind := FJobKind;
  Url := FJobUrl;
  ProfName := FJobName;
  DoActivate := FJobActivate;
  ProfileId := FJobProfileId;
  ProfileName := FJobProfileName;
  FJobCancelling := False;
  YAML := '';
  TrValid := False;
  TrUp := 0;
  TrDn := 0;
  TrTotal := 0;
  TrExpire := 0;
  try
    Job.GetState(Stage, Detail, Err, Cancelled);
    if Stage = pjsFinished then
    begin
      YAML := Job.GetYAML;
      Job.GetTrafficInfo(TrValid, TrUp, TrDn, TrTotal, TrExpire);
    end;
  finally
    Job.Free;
  end;

  if Cancelled or (Stage = pjsCancelled) then
  begin
    ShowToast('已取消订阅任务', lkInfo);
    Exit;
  end;

  if Stage <> pjsFinished then
  begin
    if Err = '' then Err := '未知错误';
    FCore.AddLog('订阅任务失败：' + Err, lkError);
    ShowToast('订阅任务失败，详情见「日志」页', lkError);
    MsgDlg(Self, '订阅任务失败', Err, lkError);
    Exit;
  end;

  if YAML = '' then
  begin
    ShowToast('订阅任务未返回有效配置', lkError);
    Exit;
  end;

  if Kind = pjkImportUrl then
  begin
    ProfName := UniqueProfileName(FCore, ProfName);
    if not FCore.Profiles.AddProfile(ProfName, YAML, Url, P, AddErr) then
    begin
      ShowToast('导入失败：' + AddErr, lkError);
      Exit;
    end;
    if TrValid then
      FCore.Profiles.SetTrafficInfo(P.Id, True, TrUp, TrDn, TrTotal, TrExpire);
    FProfiles.Reload;
    if DoActivate then
    begin
      if UseProfile(P.Id) and (not FCore.Running) then
        ShowToast('已导入并启用订阅「' + CleanDisplayName(P.Name) + '」', lkSuccess);
    end
    else
      ShowToast('已导入订阅「' + CleanDisplayName(P.Name) + '」', lkSuccess);
    FProfiles.Reload;
  end
  else
  begin
    if not FCore.Profiles.Find(ProfileId, P) then
    begin
      ShowToast('配置已不存在，订阅更新结果已丢弃', lkWarn);
      Exit;
    end;
    Screen.Cursor := crHourGlass;
    try
      if not SaveProfileYaml(ProfileId, YAML, AddErr) then
      begin
        FCore.AddLog('应用订阅更新失败：' + AddErr, lkError);
        MsgDlg(Self, '应用订阅失败', AddErr, lkError);
        ShowPage(5);
        Exit;
      end;
    finally
      Screen.Cursor := crDefault;
    end;
    if TrValid then
      FCore.Profiles.SetTrafficInfo(ProfileId, True, TrUp, TrDn, TrTotal, TrExpire);
    FProfiles.Reload;
    ShowToast('订阅「' + CleanDisplayName(ProfileName) + '」已更新', lkSuccess);
    if FCore.Settings.ActiveProfileId = ProfileId then
      QueueAutoDelayTest;
  end;
end;

{ ---------------- Settings ---------------- }

procedure TMainForm.SettingsSave(Sender: TObject);
var
  S, Old, S2: TAppSettings;
  Err, PErr: string;
  NeedRestart, WasProxy, AutoChanged: Boolean;
  AutoRunOK: Boolean;
begin
  if FProfileJob <> nil then
  begin
    ShowToast('订阅任务进行中，请稍候再保存设置', lkWarn);
    Exit;
  end;
  Old := FCore.Settings;
  S := Old;
  if not FSettings.ApplyToSettings(S, Err) then
  begin
    MsgDlg(Self, '无法保存设置', Err, lkWarn);
    Exit;
  end;

  AutoChanged := FCore.IsAutoRunOn <> S.AutoRun;
  if AutoChanged then
  begin
    AutoRunOK := FCore.SetAutoRun(S.AutoRun, Err);
    if not AutoRunOK then
    begin
      MsgDlg(Self, '开机启动设置失败', Err, lkWarn);
      Exit;
    end;
  end;

  NeedRestart := FCore.Running and (
    (Old.MixedPort <> S.MixedPort) or (Old.ControllerPort <> S.ControllerPort) or
    (Old.Secret <> S.Secret) or (Old.AllowLan <> S.AllowLan) or
    (Old.LogLevel <> S.LogLevel) or (Old.TestUrl <> S.TestUrl) or
    (Old.ProxyLanTailscale <> S.ProxyLanTailscale));
  S.SystemProxy := Old.SystemProxy;
  FCore.Settings := S;
  FCore.SaveSettings;

  if NeedRestart then
  begin
    WasProxy := FCore.IsSystemProxyOn;
    if WasProxy and (Old.MixedPort <> S.MixedPort) then
    begin
      FCore.SetSystemProxy(False, PErr);
      S2 := FCore.Settings;
      S2.SystemProxy := False;
      FCore.Settings := S2;
      FCore.SaveSettings;
    end;
    Screen.Cursor := crHourGlass;
    try
      if FCore.RestartCore(Err) then
      begin
        if WasProxy then
        begin
          if FCore.SetSystemProxy(True, PErr) then
          begin
            S2 := FCore.Settings;
            S2.SystemProxy := True;
            FCore.Settings := S2;
            FCore.SaveSettings;
          end
          else
            ShowToast('核心已重启，但系统代理开启失败：' + PErr, lkWarn);
        end;
        RefreshAfterCoreChange;
        ShowToast('设置已保存并应用，核心已重启', lkSuccess);
      end
      else
      begin
        if FCore.IsSystemProxyOn then FCore.SetSystemProxy(False, PErr);
        RefreshAfterCoreChange;
        MsgDlg(Self, '核心重启失败', Err, lkError);
        ShowPage(5);
        Exit;
      end;
    finally
      Screen.Cursor := crDefault;
    end;
  end
  else
  begin
    if FCore.Running then
      FCore.AddLog('设置已更新（无需重启核心）。', lkInfo);
    ShowToast('设置已保存', lkSuccess);
  end;
  UpdateChrome;
  UpdateSettingsInfo;
  if FCurrentPage = 0 then FDashboard.Invalidate;
end;

procedure TMainForm.SettingsReset(Sender: TObject);
var
  S: TAppSettings;
begin
  S := DefaultSettings;
  S.Mode := FCore.Settings.Mode;
  S.ActiveProfileId := FCore.Settings.ActiveProfileId;
  S.SystemProxy := FCore.Settings.SystemProxy;
  FSettings.LoadFromSettings(S);
  ShowToast('已填入默认值，点击「保存并应用」后生效', lkInfo);
end;

procedure TMainForm.SettingsOpenFolder(Kind: Integer);
var
  Path: string;
begin
  case Kind of
    0: Path := FCore.DataDir;
    1: Path := IncludeTrailingPathDelimiter(FCore.DataDir) + 'profiles';
    2: if FCore.CorePath <> '' then Path := ExtractFileDir(FCore.CorePath) else Path := IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) + 'core';
  end;
  ForceDirectories(Path);
  ShellExecuteW(Handle, 'open', PWideChar(UTF8Decode(Path)), nil, nil, SW_SHOWNORMAL);
end;

end.
