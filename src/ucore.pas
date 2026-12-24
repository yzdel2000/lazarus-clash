unit ucore;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Process, fphttpclient, fpjson, jsonparser, Registry,
  Windows, SyncObjs, Math, DateUtils, uutil, umodel;

type
  TLogBuffer = class
  private
    FLock: TCriticalSection;
    FItems: TLogLineArray;
    FHead: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const Text: string; Kind: TLogKind);
    function Drain: TLogLineArray;
    function Tail(Count: Integer): string;
    procedure Clear;
    function Count: Integer;
  end;

  TCoreManager = class;

  TCoreLogThread = class(TThread)
  private
    FProcess: TProcess;
    FBuffer: TLogBuffer;
  protected
    procedure Execute; override;
  public
    constructor Create(AProcess: TProcess; ABuffer: TLogBuffer);
  end;

  TDelayWorker = class;

  TDelayTester = class
  private
    FLock: TCriticalSection;
    FJobs: TStringList;
    FResults: array of record
      Name: string;
      Delay: Integer;
      OK: Boolean;
    end;
    FGeneration: Integer;
    FActiveWorkers: Integer;
    FPort: Integer;
    FSecret: string;
    FTestUrl: string;
    FTimeoutMs: Integer;
    function PopJob(out AName: string; AGen: Integer): Boolean;
    procedure PushResult(AGen: Integer; const AName: string; ADelay: Integer; AOK: Boolean);
    procedure WorkerDone;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Configure(APort: Integer; const ASecret, ATestUrl: string; ATimeoutMs: Integer);
    function Start(const Names: TStrings): Boolean;
    procedure Cancel;
    function Testing: Boolean;
    function TakeResult(out AName: string; out ADelay: Integer; out AOK: Boolean): Boolean;
  end;

  TDelayWorker = class(TThread)
  private
    FTester: TDelayTester;
    FGeneration: Integer;
    FPort: Integer;
    FSecret: string;
    FTestUrl: string;
    FTimeoutMs: Integer;
    procedure RunOne(const AJob: string; out ADelay: Integer; out AOK: Boolean);
  protected
    procedure Execute; override;
  public
    constructor Create(ATester: TDelayTester; AGeneration, APort, ATimeoutMs: Integer;
      const ASecret, ATestUrl: string);
  end;

  TCoreManager = class
  private
    FAppDir: string;
    FDataDir: string;
    FWorkDir: string;
    FCorePath: string;
    FSettingsPath: string;
    FRuntimePath: string;
    FSettings: TAppSettings;
    FProfiles: TProfileStore;
    FLogBuffer: TLogBuffer;
    FProcess: TProcess;
    FLogThread: TCoreLogThread;
    FRunning: Boolean;
    FStartTick: QWord;
    FVersion: string;
    FBinaryVersion: string;
    FDelay: TDelayTester;
    FDelayNames: TStringList;
    FDelayVals: TStringList;
    FLastStartError: string;
    function ResolveCorePath: string;
    procedure CleanupProcess;
    function BuildAndWriteRuntime(out Err: string): Boolean;
    function RunBinaryTest(const ConfigFile: string; out Output: string; TimeoutMs: Integer = 25000): Boolean;
    function CurrentProfileYaml(out Yaml: string; out P: TProfile): Boolean;
    procedure EnsureGeoData;
    function CoreWorkingSet: Int64;
    procedure CacheDelay(const AName: string; ADelay: Integer);
    function CachedDelay(const AName: string): Integer;
  public
    constructor Create(const AAppDir, ADataDir: string);
    destructor Destroy; override;
    function Initialize(out Err: string): Boolean;
    function SaveSettings: Boolean;
    function StartCore(out Err: string): Boolean;
    function StopCore: Boolean;
    function RestartCore(out Err: string): Boolean;
    function CheckAlive: Boolean;
    procedure AddLog(const Text: string; Kind: TLogKind = lkInfo);
    function DrainLogs: TLogLineArray;
    function FetchConnections(out Snap: TConnSnapshot; out Err: string): Boolean;
    function FetchProxies(out Groups: TProxyGroupArray; out Err: string): Boolean;
    function FetchRules(out Rules: TRuleArray; out Err: string): Boolean;
    function SelectProxy(const GroupName, NodeName: string; out Err: string): Boolean;
    function SetMode(const Mode: string; out Err: string): Boolean;
    function TestProfileYaml(const YAML: string; out Output: string): Boolean;
    function DownloadFile(const Url, DestPath: string; out Err: string): Boolean;
    function SetSystemProxy(Enable: Boolean; out Err: string): Boolean;
    function IsSystemProxyOn: Boolean;
    function SetAutoRun(Enable: Boolean; out Err: string): Boolean;
    function IsAutoRunOn: Boolean;
    function StartDelayTests(const Names: TStrings): Boolean;
    function DelayTesting: Boolean;
    function TakeDelayResult(out AName: string; out ADelay: Integer; out AOK: Boolean): Boolean;
    procedure CancelDelayTests;
    function ApiCall(const Method, Path, Body: string; out Status: Integer;
      out Resp: string; TimeoutMs: Integer = 3000): Boolean;
    property Settings: TAppSettings read FSettings write FSettings;
    property Profiles: TProfileStore read FProfiles;
    property Running: Boolean read FRunning;
    property Version: string read FVersion;
    property BinaryVersion: string read FBinaryVersion;
    property StartTick: QWord read FStartTick;
    property DataDir: string read FDataDir;
    property WorkDir: string read FWorkDir;
    property CorePath: string read FCorePath;
  end;

function HttpApiCall(APort: Integer; const ASecret, AMethod, APath, ABody: string;
  out Status: Integer; out Resp: string; ATimeoutMs: Integer): Boolean;

{ Extract the most relevant error text from Concord output. }
function CleanCoreOutput(const S: string): string;

implementation

const
  RegInetSettings = 'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  RegRun = 'Software\Microsoft\Windows\CurrentVersion\Run';
  INTERNET_OPTION_REFRESH = 37;
  INTERNET_OPTION_SETTINGS_CHANGED = 39;

function InternetSetOption(hInternet: Pointer; dwOption: DWORD; lpBuffer: Pointer;
  dwBufferLength: DWORD): BOOL; stdcall; external 'wininet.dll' name 'InternetSetOptionW';

type
  TProcessMemoryCounters = record
    cb: DWORD;
    PageFaultCount: DWORD;
    PeakWorkingSetSize: NativeUInt;
    WorkingSetSize: NativeUInt;
    QuotaPeakPagedPoolUsage: NativeUInt;
    QuotaPagedPoolUsage: NativeUInt;
    QuotaPeakNonPagedPoolUsage: NativeUInt;
    QuotaNonPagedPoolUsage: NativeUInt;
    PagefileUsage: NativeUInt;
    PeakPagefileUsage: NativeUInt;
  end;

function GetProcessMemoryInfo(hProcess: THandle; ppsmemCounters: Pointer; cb: DWORD): BOOL; stdcall;
  external 'psapi.dll' name 'GetProcessMemoryInfo';

function HttpApiCall(APort: Integer; const ASecret, AMethod, APath, ABody: string;
  out Status: Integer; out Resp: string; ATimeoutMs: Integer): Boolean;
var
  Client: TFPHTTPClient;
  ReqStream, RespStream: TStringStream;
  URL: string;
begin
  Result := False;
  Status := 0;
  Resp := '';
  Client := TFPHTTPClient.Create(nil);
  ReqStream := nil;
  RespStream := TStringStream.Create('');
  try
    try
      URL := 'http://127.0.0.1:' + IntToStr(APort) + APath;
      Client.ConnectTimeout := Min(ATimeoutMs, 1500);
      Client.IOTimeout := ATimeoutMs;
      Client.KeepConnection := False;
      Client.AllowRedirect := False;
      if ASecret <> '' then
        Client.AddHeader('Authorization', 'Bearer ' + ASecret);
      Client.AddHeader('Accept', 'application/json');
      if ABody <> '' then
      begin
        Client.AddHeader('Content-Type', 'application/json');
        ReqStream := TStringStream.Create(ABody);
        Client.RequestBody := ReqStream;
      end;
      Client.HTTPMethod(AMethod, URL, RespStream, [200, 201, 202, 204, 400, 401, 403, 404,
        405, 408, 409, 500, 502, 503, 504]);
      Status := Client.ResponseStatusCode;
      Resp := RespStream.DataString;
      Result := Status > 0;
    except
      on E: Exception do
      begin
        Result := False;
        Resp := E.Message;
        Status := 0;
      end;
    end;
  finally
    if Client.RequestBody <> nil then
      Client.RequestBody := nil;
    ReqStream.Free;
    RespStream.Free;
    Client.Free;
  end;
end;


function CleanCoreOutput(const S: string): string;
var
  T: string;
  Lines: TStringList;
  I: Integer;
  L, Msg: string;
  D: TJSONData;
  O: TJSONObject;
begin
  Result := '';
  T := Trim(S);
  if T = '' then Exit;

  // Concord -t prints a single JSON object: {"warnings":[...]} or {"error":"..."}.
  if T[1] = '{' then
  begin
    try
      D := GetJSON(T);
      try
        if D is TJSONObject then
        begin
          O := TJSONObject(D);
          Msg := JStr(O, 'error', '');
          if Msg <> '' then Exit(Msg);
        end;
      finally
        D.Free;
      end;
    except
    end;
  end;

  Msg := '';
  Lines := TStringList.Create;
  try
    Lines.Text := StringReplace(S, #13#10, #10, [rfReplaceAll]);
    Lines.Text := StringReplace(Lines.Text, #13, #10, [rfReplaceAll]);
    for I := 0 to Lines.Count - 1 do
    begin
      L := Trim(Lines[I]);
      if L = '' then Continue;
      if (Pos('[ERROR]', L) > 0) or (Pos('[FATAL]', L) > 0) then
      begin
        if Pos(']', L) > 0 then L := Trim(Copy(L, Pos(']', L) + 1, MaxInt));
        if Msg <> '' then Msg := Msg + #10;
        Msg := Msg + L;
      end
      else if Msg = '' then
      begin
        if (Pos('level=fatal', L) > 0) or (Pos('level=error', L) > 0) then
        begin
          if Pos('msg="', L) > 0 then
          begin
            T := Copy(L, Pos('msg="', L) + 5, MaxInt);
            if Pos('"', T) > 0 then T := Copy(T, 1, Pos('"', T) - 1);
            L := T;
          end;
          Msg := L;
        end;
      end;
    end;
    if Msg = '' then
    begin
      for I := 0 to Lines.Count - 1 do
      begin
        L := Trim(Lines[I]);
        if (L <> '') and (Pos('[INFO]', L) = 0) and (Pos('[WARNING]', L) = 0) and
          (Pos('test is successful', L) = 0) and (Pos('test failed', L) = 0) then
        begin
          Msg := L;
          Break;
        end;
      end;
    end;
  finally
    Lines.Free;
  end;
  if Msg = '' then Msg := T;
  Result := Msg;
end;

{ ---------------- TLogBuffer ---------------- }

constructor TLogBuffer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FHead := 0;
  SetLength(FItems, 0);
end;

destructor TLogBuffer.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TLogBuffer.Add(const Text: string; Kind: TLogKind);
var
  N, NewCap, Drop: Integer;
  Tmp: TLogLineArray;
begin
  FLock.Enter;
  try
    N := Length(FItems) - FHead;
    if N >= 5000 then
    begin
      Drop := 1500;
      if Drop > N then Drop := N;
      Inc(FHead, Drop);
    end;
    if FHead > 0 then
    begin
      N := Length(FItems) - FHead;
      if N < 0 then N := 0;
      if N > 0 then
        FItems := Copy(FItems, FHead, N)
      else
        SetLength(FItems, 0);
      FHead := 0;
    end;
    N := Length(FItems);
    SetLength(FItems, N + 1);
    FItems[N].Text := Text;
    FItems[N].Kind := Kind;
    FItems[N].Time := Now;
  finally
    FLock.Leave;
  end;
end;

function TLogBuffer.Drain: TLogLineArray;
var
  N: Integer;
begin
  FLock.Enter;
  try
    N := Length(FItems) - FHead;
    if N < 0 then N := 0;
    if N > 0 then
      Result := Copy(FItems, FHead, N)
    else
      SetLength(Result, 0);
    SetLength(FItems, 0);
    FHead := 0;
  finally
    FLock.Leave;
  end;
end;

function TLogBuffer.Tail(Count: Integer): string;
var
  I, Start: Integer;
begin
  Result := '';
  FLock.Enter;
  try
    Start := Length(FItems) - Count;
    if Start < FHead then Start := FHead;
    for I := Start to High(FItems) do
    begin
      if Result <> '' then Result := Result + #10;
      Result := Result + FItems[I].Text;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TLogBuffer.Clear;
begin
  FLock.Enter;
  try
    SetLength(FItems, 0);
    FHead := 0;
  finally
    FLock.Leave;
  end;
end;

function TLogBuffer.Count: Integer;
begin
  FLock.Enter;
  try
    Result := Length(FItems) - FHead;
    if Result < 0 then Result := 0;
  finally
    FLock.Leave;
  end;
end;

{ ---------------- TCoreLogThread ---------------- }

function CoreLogKind(const L: string): TLogKind;
begin
  if (Pos('[ERROR]', L) > 0) or (Pos('[FATAL]', L) > 0) or
    (Pos('level=fatal', L) > 0) or (Pos('level=error', L) > 0) then
    Result := lkError
  else if (Pos('[WARNING]', L) > 0) or (Pos('[WARN]', L) > 0) or
    (Pos('level=warning', L) > 0) then
    Result := lkWarn
  else
    Result := lkCore;
end;

constructor TCoreLogThread.Create(AProcess: TProcess; ABuffer: TLogBuffer);
begin
  FProcess := AProcess;
  FBuffer := ABuffer;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TCoreLogThread.Execute;
var
  Buf: array[0..4095] of Byte;
  N, P: Integer;
  Chunk, Pending, Line: string;
begin
  Pending := '';
  while not Terminated do
  begin
    try
      N := FProcess.Output.Read(Buf[0], SizeOf(Buf));
    except
      Break;
    end;
    if N <= 0 then Break;
    SetLength(Chunk, N);
    Move(Buf[0], Chunk[1], N);
    Pending := Pending + Chunk;
    while True do
    begin
      P := Pos(#10, Pending);
      if P = 0 then Break;
      Line := Copy(Pending, 1, P - 1);
      Delete(Pending, 1, P);
      if (Line <> '') and (Line[Length(Line)] = #13) then
        SetLength(Line, Length(Line) - 1);
      if Line <> '' then
        FBuffer.Add(Line, CoreLogKind(Line));
    end;
  end;
  if Pending <> '' then
  begin
    Line := StringReplace(Pending, #13, '', [rfReplaceAll]);
    if Trim(Line) <> '' then
      FBuffer.Add(Line, CoreLogKind(Line));
  end;
end;

{ ---------------- TDelayTester ---------------- }

constructor TDelayTester.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FJobs := TStringList.Create;
  FJobs.CaseSensitive := True;
  FGeneration := 0;
  FActiveWorkers := 0;
  FPort := 9090;
  FSecret := '';
  FTestUrl := 'https://www.gstatic.com/generate_204';
  FTimeoutMs := 5000;
  SetLength(FResults, 0);
end;

destructor TDelayTester.Destroy;
begin
  Cancel;
  while Testing do
    Sleep(10);
  FJobs.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TDelayTester.Configure(APort: Integer; const ASecret, ATestUrl: string; ATimeoutMs: Integer);
begin
  FLock.Enter;
  try
    FPort := APort;
    FSecret := ASecret;
    if Trim(ATestUrl) <> '' then FTestUrl := Trim(ATestUrl);
    FTimeoutMs := ATimeoutMs;
  finally
    FLock.Leave;
  end;
end;

function TDelayTester.Start(const Names: TStrings): Boolean;
var
  I, Count, Workers: Integer;
  Uniq: TStringList;
begin
  Result := False;
  if Names = nil then Exit;
  FLock.Enter;
  try
    if FActiveWorkers > 0 then Exit;
    Inc(FGeneration);
    FJobs.Clear;
    SetLength(FResults, 0);

    Uniq := TStringList.Create;
    try
      Uniq.CaseSensitive := True;
      Uniq.Sorted := True;
      Uniq.Duplicates := dupIgnore;
      for I := 0 to Names.Count - 1 do
        if Trim(Names[I]) <> '' then
          Uniq.Add(Names[I]);
      for I := 0 to Uniq.Count - 1 do
        FJobs.Add(Uniq[I]);
      Count := FJobs.Count;
    finally
      Uniq.Free;
    end;

    if Count = 0 then Exit;
    Workers := Min(4, Count);
    FActiveWorkers := Workers;
    for I := 0 to Workers - 1 do
      TDelayWorker.Create(Self, FGeneration, FPort, FTimeoutMs, FSecret, FTestUrl);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TDelayTester.Cancel;
begin
  FLock.Enter;
  try
    Inc(FGeneration);
    FJobs.Clear;
    SetLength(FResults, 0);
  finally
    FLock.Leave;
  end;
end;

function TDelayTester.Testing: Boolean;
begin
  FLock.Enter;
  try
    Result := FActiveWorkers > 0;
  finally
    FLock.Leave;
  end;
end;

function TDelayTester.PopJob(out AName: string; AGen: Integer): Boolean;
begin
  Result := False;
  AName := '';
  FLock.Enter;
  try
    if FGeneration <> AGen then Exit;
    if FJobs.Count = 0 then Exit;
    AName := FJobs[0];
    FJobs.Delete(0);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TDelayTester.PushResult(AGen: Integer; const AName: string; ADelay: Integer; AOK: Boolean);
var
  N: Integer;
begin
  FLock.Enter;
  try
    if FGeneration <> AGen then Exit;
    N := Length(FResults);
    SetLength(FResults, N + 1);
    FResults[N].Name := AName;
    FResults[N].Delay := ADelay;
    FResults[N].OK := AOK;
  finally
    FLock.Leave;
  end;
end;

procedure TDelayTester.WorkerDone;
begin
  FLock.Enter;
  try
    if FActiveWorkers > 0 then Dec(FActiveWorkers);
  finally
    FLock.Leave;
  end;
end;

function TDelayTester.TakeResult(out AName: string; out ADelay: Integer; out AOK: Boolean): Boolean;
var
  N, I: Integer;
  Tmp: array of record
    Name: string;
    Delay: Integer;
    OK: Boolean;
  end;
begin
  Result := False;
  AName := '';
  ADelay := 0;
  AOK := False;
  FLock.Enter;
  try
    N := Length(FResults);
    if N = 0 then Exit;
    AName := FResults[0].Name;
    ADelay := FResults[0].Delay;
    AOK := FResults[0].OK;
    if N > 1 then
    begin
      SetLength(Tmp, N - 1);
      for I := 1 to N - 1 do
      begin
        Tmp[I - 1].Name := FResults[I].Name;
        Tmp[I - 1].Delay := FResults[I].Delay;
        Tmp[I - 1].OK := FResults[I].OK;
      end;
      SetLength(FResults, N - 1);
      for I := 0 to N - 2 do
      begin
        FResults[I].Name := Tmp[I].Name;
        FResults[I].Delay := Tmp[I].Delay;
        FResults[I].OK := Tmp[I].OK;
      end;
    end
    else
      SetLength(FResults, 0);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

constructor TDelayWorker.Create(ATester: TDelayTester; AGeneration, APort, ATimeoutMs: Integer;
  const ASecret, ATestUrl: string);
begin
  FTester := ATester;
  FGeneration := AGeneration;
  FPort := APort;
  FSecret := ASecret;
  FTestUrl := ATestUrl;
  FTimeoutMs := ATimeoutMs;
  FreeOnTerminate := True;
  inherited Create(False);
end;

procedure TDelayWorker.RunOne(const AJob: string; out ADelay: Integer; out AOK: Boolean);
var
  URL, Resp: string;
  Status: Integer;
  D: TJSONData;
  O: TJSONObject;
  V: Int64;
begin
  ADelay := -1;
  AOK := False;
  URL := 'http://127.0.0.1:' + IntToStr(FPort) + '/proxies/' + UrlEncode(AJob) +
    '/delay?timeout=' + IntToStr(FTimeoutMs) + '&url=' + UrlEncode(FTestUrl);
  if not HttpApiCall(FPort, FSecret, 'GET', '/proxies/' + UrlEncode(AJob) +
    '/delay?timeout=' + IntToStr(FTimeoutMs) + '&url=' + UrlEncode(FTestUrl),
    '', Status, Resp, FTimeoutMs + 1500) then
  begin
    ADelay := -1;
    AOK := False;
    Exit;
  end;
  if (Status = 200) and (Resp <> '') then
  begin
    try
      D := GetJSON(Resp);
      try
        if D is TJSONObject then
        begin
          O := TJSONObject(D);
          V := JInt(O, 'delay', 0);
          if V > 0 then
          begin
            ADelay := Integer(V);
            AOK := True;
          end;
        end;
      finally
        D.Free;
      end;
    except
      ADelay := -1;
      AOK := False;
    end;
  end;
end;

procedure TDelayWorker.Execute;
var
  Job: string;
  Delay: Integer;
  OK: Boolean;
begin
  while not Terminated do
  begin
    if not FTester.PopJob(Job, FGeneration) then Break;
    RunOne(Job, Delay, OK);
    FTester.PushResult(FGeneration, Job, Delay, OK);
  end;
  FTester.WorkerDone;
end;

{ ---------------- TCoreManager ---------------- }

constructor TCoreManager.Create(const AAppDir, ADataDir: string);
begin
  inherited Create;
  FAppDir := ExcludeTrailingPathDelimiter(AAppDir);
  FDataDir := ExcludeTrailingPathDelimiter(ADataDir);
  FWorkDir := IncludeTrailingPathDelimiter(FDataDir) + 'work';
  FSettingsPath := IncludeTrailingPathDelimiter(FDataDir) + 'settings.json';
  FRuntimePath := IncludeTrailingPathDelimiter(FDataDir) + 'runtime\config.yaml';
  FLogBuffer := TLogBuffer.Create;
  FDelay := TDelayTester.Create;
  FDelayNames := TStringList.Create;
  FDelayNames.CaseSensitive := True;
  FDelayVals := TStringList.Create;
  ForceDirectories(FDataDir);
  ForceDirectories(FWorkDir);
  FProfiles := TProfileStore.Create(FDataDir);
  FSettings := DefaultSettings;
  FProcess := nil;
  FLogThread := nil;
  FRunning := False;
  FStartTick := 0;
  FVersion := '';
  FBinaryVersion := '';
end;

destructor TCoreManager.Destroy;
begin
  CancelDelayTests;
  if FRunning or (FProcess <> nil) then
    StopCore;
  FDelay.Free;
  FDelayNames.Free;
  FDelayVals.Free;
  FLogBuffer.Free;
  FProfiles.Free;
  inherited Destroy;
end;

procedure TCoreManager.AddLog(const Text: string; Kind: TLogKind);
begin
  FLogBuffer.Add(Text, Kind);
  if (Kind in [lkWarn, lkError]) and (Text <> '') then
    FLastStartError := Text;
end;

function TCoreManager.DrainLogs: TLogLineArray;
begin
  Result := FLogBuffer.Drain;
end;

function FindConcordZip(const AppDir: string): string;
var
  SR: TSearchRec;
begin
  Result := '';
  if SysUtils.FindFirst(IncludeTrailingPathDelimiter(AppDir) + 'concord-*.zip', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Attr and faDirectory) = 0 then
      begin
        Result := IncludeTrailingPathDelimiter(AppDir) + SR.Name;
        Break;
      end;
    until SysUtils.FindNext(SR) <> 0;
    SysUtils.FindClose(SR);
  end;
end;

function ExtractZipTo(const ZipSrc, DestDir: string): Boolean;
var
  TarExe, PS, Cmd: string;
  P: TProcess;
begin
  Result := False;
  ForceDirectories(DestDir);
  TarExe := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\tar.exe';
  if FileExists(TarExe) then
  begin
    P := TProcess.Create(nil);
    try
      P.Executable := TarExe;
      P.Parameters.Add('-xf');
      P.Parameters.Add(ZipSrc);
      P.Parameters.Add('-C');
      P.Parameters.Add(DestDir);
      P.Options := [poNoConsole, poWaitOnExit];
      try
        P.Execute;
        P.WaitOnExit(60000);
        Result := P.ExitStatus = 0;
      except
        Result := False;
      end;
    finally
      P.Free;
    end;
  end;
  if Result then Exit;
  PS := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\WindowsPowerShell\v1.0\powershell.exe';
  if not FileExists(PS) then PS := 'powershell.exe';
  P := TProcess.Create(nil);
  try
    P.Executable := PS;
    P.Parameters.Add('-NoProfile');
    P.Parameters.Add('-ExecutionPolicy');
    P.Parameters.Add('Bypass');
    P.Parameters.Add('-Command');
    Cmd := 'Expand-Archive -LiteralPath ''' + StringReplace(ZipSrc, '''', '''''', [rfReplaceAll]) +
      ''' -DestinationPath ''' + StringReplace(DestDir, '''', '''''', [rfReplaceAll]) + ''' -Force';
    P.Parameters.Add(Cmd);
    P.Options := [poNoConsole, poWaitOnExit];
    try
      P.Execute;
      P.WaitOnExit(60000);
      Result := P.ExitStatus = 0;
    except
      Result := False;
    end;
  finally
    P.Free;
  end;
end;

function TCoreManager.ResolveCorePath: string;
var
  Candidates: array[0..5] of string;
  I: Integer;
  SR: TSearchRec;
  Found, ZipSrc, DestDir, ExeDir, DllPath: string;
begin
  Result := '';
  Candidates[0] := IncludeTrailingPathDelimiter(FAppDir) + 'core\concord.exe';
  Candidates[1] := IncludeTrailingPathDelimiter(FAppDir) + 'core\concord\concord.exe';
  Candidates[2] := IncludeTrailingPathDelimiter(FAppDir) + 'concord.exe';
  Candidates[3] := IncludeTrailingPathDelimiter(FAppDir) + 'bin\concord.exe';
  Candidates[4] := IncludeTrailingPathDelimiter(FAppDir) + 'concord\concord.exe';
  Candidates[5] := IncludeTrailingPathDelimiter(FAppDir) + 'core\concord-windows-amd64.exe';
  Found := '';
  for I := Low(Candidates) to High(Candidates) do
    if FileExists(Candidates[I]) then
    begin
      Found := Candidates[I];
      Break;
    end;

  // Look for any concord*.exe in core\
  if Found = '' then
  begin
    if SysUtils.FindFirst(IncludeTrailingPathDelimiter(FAppDir) + 'core\concord*.exe', faAnyFile, SR) = 0 then
    begin
      repeat
        if (SR.Attr and faDirectory) = 0 then
        begin
          Found := IncludeTrailingPathDelimiter(FAppDir) + 'core\' + SR.Name;
          Break;
        end;
      until SysUtils.FindNext(SR) <> 0;
      SysUtils.FindClose(SR);
    end;
  end;

  ZipSrc := FindConcordZip(FAppDir);
  DestDir := IncludeTrailingPathDelimiter(FAppDir) + 'core';

  // Try to extract the bundled release zip automatically.
  if Found = '' then
  begin
    if ZipSrc = '' then Exit;
    ExtractZipTo(ZipSrc, DestDir);
    if FileExists(IncludeTrailingPathDelimiter(DestDir) + 'concord.exe') then
      Found := IncludeTrailingPathDelimiter(DestDir) + 'concord.exe';
    if Found = '' then
    begin
      // Some releases use a nested folder inside the archive.
      if SysUtils.FindFirst(IncludeTrailingPathDelimiter(DestDir) + 'concord*', faDirectory, SR) = 0 then
      begin
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') and
            FileExists(IncludeTrailingPathDelimiter(DestDir) + SR.Name + '\concord.exe') then
          begin
            Found := IncludeTrailingPathDelimiter(DestDir) + SR.Name + '\concord.exe';
            Break;
          end;
        until SysUtils.FindNext(SR) <> 0;
        SysUtils.FindClose(SR);
      end;
    end;
  end;

  if Found = '' then Exit;

  // concord.exe needs concord_tsnet.dll in the same directory.
  ExeDir := ExcludeTrailingPathDelimiter(ExtractFileDir(Found));
  DllPath := IncludeTrailingPathDelimiter(ExeDir) + 'concord_tsnet.dll';
  if not FileExists(DllPath) and (ZipSrc <> '') then
    ExtractZipTo(ZipSrc, ExeDir);

  Result := Found;
end;

procedure TCoreManager.EnsureGeoData;
const
  GeoFiles: array[0..3] of string = ('geoip.metadb', 'geosite.dat', 'geoip.dat', 'ASN.mmdb');
var
  SrcDir, Src, Dst: string;
  I: Integer;
  FSIn, FSOut: TFileStream;
begin
  SrcDir := IncludeTrailingPathDelimiter(FAppDir) + 'core\geo';
  if not DirectoryExists(SrcDir) then Exit;
  for I := Low(GeoFiles) to High(GeoFiles) do
  begin
    Src := IncludeTrailingPathDelimiter(SrcDir) + GeoFiles[I];
    Dst := IncludeTrailingPathDelimiter(FWorkDir) + GeoFiles[I];
    if not FileExists(Src) then Continue;
    if FileExists(Dst) and (FileAge(Dst) >= FileAge(Src)) then Continue;
    try
      FSIn := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
      try
        FSOut := TFileStream.Create(Dst, fmCreate);
        try
          FSOut.CopyFrom(FSIn, 0);
        finally
          FSOut.Free;
        end;
      finally
        FSIn.Free;
      end;
    except
      // If copying fails, Concord can still try to load its bundled data.
    end;
  end;
end;

function TCoreManager.Initialize(out Err: string): Boolean;
var
  P: TProfile;
  OutTxt, DistPath, DllPath: string;
  D: TJSONData;
begin
  Result := False;
  Err := '';
  ForceDirectories(FDataDir);
  ForceDirectories(FWorkDir);
  EnsureGeoData;
  FSettings := LoadSettings(FSettingsPath);
  FProfiles.Reload;
  FProfiles.EnsureDefault;
  if not FProfiles.ActiveProfile(FSettings.ActiveProfileId, P) then
  begin
    Err := '没有可用的配置文件。';
    Exit;
  end;
  if FSettings.ActiveProfileId <> P.Id then
  begin
    FSettings.ActiveProfileId := P.Id;
    umodel.SaveSettings(FSettingsPath, FSettings);
  end;

  FCorePath := ResolveCorePath;
  if (FCorePath = '') or not FileExists(FCorePath) then
  begin
    Err := '未找到 Concord 核心。' + #10 +
      '请确认 core\concord.exe 存在，或将 concord-*.zip 发行包放在程序目录中，程序会自动解压。';
    Exit;
  end;
  DllPath := IncludeTrailingPathDelimiter(ExtractFileDir(FCorePath)) + 'concord_tsnet.dll';
  if not FileExists(DllPath) then
  begin
    Err := '未找到 Concord 运行库 concord_tsnet.dll。' + #10 +
      '请将 concord_tsnet.dll 与 concord.exe 放在同一目录（通常是 core 目录）。';
    Exit;
  end;

  // Read the core version from dist.json shipped beside concord.exe.
  FBinaryVersion := '';
  DistPath := IncludeTrailingPathDelimiter(ExtractFileDir(FCorePath)) + 'dist.json';
  if ReadFileText(DistPath, OutTxt) then
  begin
    try
      D := GetJSON(TrimBOM(OutTxt));
      try
        if D is TJSONObject then
          FBinaryVersion := Trim(JStr(TJSONObject(D), 'version', ''));
      finally
        D.Free;
      end;
    except
      FBinaryVersion := '';
    end;
  end;
  if FBinaryVersion <> '' then
  begin
    if FBinaryVersion[1] <> 'v' then
      FBinaryVersion := 'v' + FBinaryVersion;
  end
  else
    FBinaryVersion := 'v0.1.1';

  // If proxy is still pointing at us from an unclean previous exit and core will not start, reset it.
  if (not FSettings.AutoStartCore) and IsSystemProxyOn then
  begin
    SetSystemProxy(False, Err);
    Err := '';
  end;
  Result := True;
end;

function TCoreManager.SaveSettings: Boolean;
begin
  umodel.SaveSettings(FSettingsPath, FSettings);
  Result := True;
end;

function TCoreManager.CurrentProfileYaml(out Yaml: string; out P: TProfile): Boolean;
begin
  Result := False;
  Yaml := '';
  if not FProfiles.ActiveProfile(FSettings.ActiveProfileId, P) then Exit;
  Result := FProfiles.GetYaml(P.Id, Yaml);
end;

function TCoreManager.BuildAndWriteRuntime(out Err: string): Boolean;
var
  Yaml, Runtime: string;
  P: TProfile;
begin
  Result := False;
  Err := '';
  if not CurrentProfileYaml(Yaml, P) then
  begin
    Err := '无法读取当前配置文件。';
    Exit;
  end;
  Runtime := BuildRuntimeConfig(Yaml, FSettings);
  ForceDirectories(FWorkDir);
  ForceDirectories(ExtractFileDir(FRuntimePath));
  if not WriteFileText(FRuntimePath, Runtime) then
  begin
    Err := '无法写入运行时配置：' + FRuntimePath;
    Exit;
  end;
  Result := True;
end;

procedure TCoreManager.CleanupProcess;
begin
  if FLogThread <> nil then
  begin
    if (FProcess <> nil) and FProcess.Running then
    begin
      try
        FProcess.Terminate(0);
      except
      end;
    end;
    if FProcess <> nil then
    begin
      try
        FProcess.WaitOnExit(3000);
      except
      end;
    end;
    FLogThread.Terminate;
    FLogThread.WaitFor;
    FreeAndNil(FLogThread);
  end
  else if FProcess <> nil then
  begin
    if FProcess.Running then
    begin
      try
        FProcess.Terminate(0);
        FProcess.WaitOnExit(3000);
      except
      end;
    end;
  end;
  FreeAndNil(FProcess);
end;

function TCoreManager.StartCore(out Err: string): Boolean;
var
  Deadline: QWord;
  Status, CountBefore: Integer;
  Resp, Ver, Fresh: string;
  D: TJSONData;
  O: TJSONObject;
  LogTail: string;
begin
  Result := False;
  Err := '';
  FLastStartError := '';
  if FRunning then Exit(True);
  if not BuildAndWriteRuntime(Err) then Exit;

  FDelay.Configure(FSettings.ControllerPort, FSettings.Secret, FSettings.TestUrl, 5000);
  AddLog('正在启动核心：' + ExtractFileName(FCorePath) + '（数据目录：' + FWorkDir + '）', lkInfo);
  CountBefore := FLogBuffer.Count;

  FProcess := TProcess.Create(nil);
  FProcess.Executable := FCorePath;
  FProcess.CurrentDirectory := FWorkDir;
  FProcess.Parameters.Add('run');
  FProcess.Parameters.Add('-c');
  FProcess.Parameters.Add(FRuntimePath);
  FProcess.Parameters.Add('-d');
  FProcess.Parameters.Add(FWorkDir);
  FProcess.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
  try
    FProcess.Execute;
  except
    on E: Exception do
    begin
      Err := '无法启动核心进程：' + E.Message;
      CleanupProcess;
      Exit;
    end;
  end;
  FLogThread := TCoreLogThread.Create(FProcess, FLogBuffer);

  Ver := '';
  Deadline := GetTickCount64 + 10000;
  while GetTickCount64 < Deadline do
  begin
    if not FProcess.Running then Break;
    if HttpApiCall(FSettings.ControllerPort, FSettings.Secret, 'GET', '/version', '', Status, Resp, 350) and
      (Status = 200) then
    begin
      try
        D := GetJSON(Resp);
        try
          if D is TJSONObject then
          begin
            O := TJSONObject(D);
            Ver := JStr(O, 'version', '');
          end;
        finally
          D.Free;
        end;
      except
        Ver := '';
      end;
      if Ver <> '' then Break;
    end;
    Sleep(70);
  end;

  // Concord may keep running with its built-in default profile when the
  // profile fails to apply. Treat that state as a startup failure.
  Fresh := '';
  if Ver <> '' then
  begin
    Sleep(200);
    if FLogBuffer.Count > CountBefore then
      Fresh := FLogBuffer.Tail(FLogBuffer.Count - CountBefore);
    if (Pos('config apply failed', Fresh) > 0) or
      (Pos('falling back to the built-in default', Fresh) > 0) or
      (Pos('running the built-in default', Fresh) > 0) then
    begin
      CleanupProcess;
      Err := '核心启动失败：' + #10 + CleanCoreOutput(Fresh);
      AddLog(Err, lkError);
      Exit;
    end;
  end;

  if Ver = '' then
  begin
    if FLogBuffer.Count > CountBefore then
      LogTail := Trim(FLogBuffer.Tail(FLogBuffer.Count - CountBefore))
    else
      LogTail := Trim(FLogBuffer.Tail(4));
    CleanupProcess;
    if LogTail <> '' then
      Err := '核心启动失败：' + #10 + LogTail
    else
      Err := '核心启动失败：进程未能在预期时间内响应 127.0.0.1:' + IntToStr(FSettings.ControllerPort) + ' 的控制接口。';
    AddLog(Err, lkError);
    Exit;
  end;

  FRunning := True;
  FStartTick := GetTickCount64;
  FVersion := Ver;
  AddLog('核心已启动：Concord ' + FVersion + '，混合端口 127.0.0.1:' + IntToStr(FSettings.MixedPort), lkSuccess);
  Result := True;
end;

function TCoreManager.StopCore: Boolean;
begin
  Result := True;
  if FProcess <> nil then
  begin
    AddLog('正在停止核心…', lkInfo);
    CleanupProcess;
    AddLog('核心已停止。', lkInfo);
  end;
  FRunning := False;
  FStartTick := 0;
end;

function TCoreManager.RestartCore(out Err: string): Boolean;
begin
  StopCore;
  Result := StartCore(Err);
end;

function TCoreManager.CheckAlive: Boolean;
begin
  Result := True;
  if not FRunning then Exit;
  if FProcess = nil then
  begin
    FRunning := False;
    Result := False;
    Exit;
  end;
  if not FProcess.Running then
  begin
    CleanupProcess;
    FRunning := False;
    FStartTick := 0;
    AddLog('核心进程已退出。', lkError);
    Result := False;
  end;
end;

function TCoreManager.ApiCall(const Method, Path, Body: string; out Status: Integer;
  out Resp: string; TimeoutMs: Integer): Boolean;
begin
  Result := HttpApiCall(FSettings.ControllerPort, FSettings.Secret, Method, Path, Body,
    Status, Resp, TimeoutMs);
end;

function TCoreManager.FetchConnections(out Snap: TConnSnapshot; out Err: string): Boolean;
var
  Status: Integer;
  Resp: string;
  D: TJSONData;
  Root, C, Meta, Extra: TJSONObject;
  Arr, ChainsArr: TJSONArray;
  I, J, N: Integer;
  Item: TConnInfo;
  Host, DestIP, Port, Dest, Rule: string;
  Ch: TStringList;
begin
  Result := False;
  Err := '';
  Snap.UpTotal := 0;
  Snap.DownTotal := 0;
  Snap.Memory := 0;
  SetLength(Snap.Items, 0);
  if not ApiCall('GET', '/connections', '', Status, Resp, 2000) then
  begin
    Err := Resp;
    Exit;
  end;
  if Status <> 200 then
  begin
    Err := '控制接口返回 HTTP ' + IntToStr(Status);
    Exit;
  end;
  try
    D := GetJSON(Resp);
    try
      if not (D is TJSONObject) then
      begin
        Err := '连接数据格式错误。';
        Exit;
      end;
      Root := TJSONObject(D);
      Snap.UpTotal := JInt(Root, 'uploadTotal', 0);
      Snap.DownTotal := JInt(Root, 'downloadTotal', 0);
      // Concord's /connections "memory" field is not the process RSS;
      // report the actual working set of the running core process.
      Snap.Memory := CoreWorkingSet;
      Arr := JArr(Root, 'connections');
      if Arr <> nil then
      begin
        for I := 0 to Arr.Count - 1 do
        begin
          if not (Arr.Items[I] is TJSONObject) then Continue;
          C := TJSONObject(Arr.Items[I]);
          FillChar(Item, SizeOf(Item), 0);
          Item.Id := JStr(C, 'id');
          Meta := JObj(C, 'metadata');
          Host := JStr(Meta, 'host');
          if Host = '' then Host := JStr(Meta, 'sniffHost');
          DestIP := JStr(Meta, 'destinationIP');
          Port := JStr(Meta, 'destinationPort');
          Dest := '';
          if DestIP <> '' then
          begin
            if Port <> '' then Dest := DestIP + ':' + Port else Dest := DestIP;
          end;
          if Host = '' then Host := Dest;
          if Host = '' then Host := '(未知主机)';
          Item.Host := Host;
          Item.Dest := Dest;
          Item.Network := UpperCase(JStr(Meta, 'network'));
          Item.ConnType := JStr(Meta, 'type');
          Item.Rule := JStr(C, 'rule');
          Item.RulePayload := JStr(C, 'rulePayload');
          Item.Process := ExtractFileName(JStr(Meta, 'processPath'));
          if Item.Process = '' then Item.Process := JStr(Meta, 'process');
          ChainsArr := JArr(C, 'chains');
          Ch := TStringList.Create;
          try
            if ChainsArr <> nil then
              for J := ChainsArr.Count - 1 downto 0 do
                Ch.Add(CleanDisplayName(ChainsArr.Items[J].AsString));
            Item.Chains := '';
            for J := 0 to Ch.Count - 1 do
            begin
              if J > 0 then Item.Chains := Item.Chains + ' → ';
              Item.Chains := Item.Chains + Ch[J];
            end;
          finally
            Ch.Free;
          end;
          Item.Upload := JInt(C, 'upload', 0);
          Item.Download := JInt(C, 'download', 0);
          N := Length(Snap.Items);
          SetLength(Snap.Items, N + 1);
          Snap.Items[N] := Item;
        end;
        // newest connections first
        N := Length(Snap.Items);
        for I := 0 to (N div 2) - 1 do
        begin
          Item := Snap.Items[I];
          Snap.Items[I] := Snap.Items[N - 1 - I];
          Snap.Items[N - 1 - I] := Item;
        end;
      end;
      Result := True;
    finally
      D.Free;
    end;
  except
    on E: Exception do
    begin
      Err := '解析连接数据失败：' + E.Message;
      Result := False;
    end;
  end;
end;

function LastHistoryDelay(NodeObj: TJSONObject): Integer;
var
  Hist: TJSONArray;
  D: TJSONData;
begin
  Result := 0;
  if NodeObj = nil then Exit;
  Hist := JArr(NodeObj, 'history');
  if (Hist = nil) or (Hist.Count = 0) then Exit;
  D := Hist.Items[Hist.Count - 1];
  if D is TJSONObject then
    Result := Integer(JInt(TJSONObject(D), 'delay', 0));
end;

function TCoreManager.CoreWorkingSet: Int64;
var
  C: TProcessMemoryCounters;
begin
  Result := 0;
  if (FProcess = nil) or not FRunning then Exit;
  FillChar(C, SizeOf(C), 0);
  C.cb := SizeOf(C);
  try
    if GetProcessMemoryInfo(FProcess.Handle, @C, SizeOf(C)) then
      Result := Int64(C.WorkingSetSize);
  except
    Result := 0;
  end;
end;

function TCoreManager.CachedDelay(const AName: string): Integer;
var
  I: Integer;
begin
  I := FDelayNames.IndexOf(AName);
  if I >= 0 then
    Result := StrToIntDef(FDelayVals[I], 0)
  else
    Result := 0;
end;

procedure TCoreManager.CacheDelay(const AName: string; ADelay: Integer);
var
  I: Integer;
begin
  if AName = '' then Exit;
  I := FDelayNames.IndexOf(AName);
  if I >= 0 then
    FDelayVals[I] := IntToStr(ADelay)
  else
  begin
    if FDelayNames.Count > 4000 then
    begin
      FDelayNames.Clear;
      FDelayVals.Clear;
    end;
    FDelayNames.Add(AName);
    FDelayVals.Add(IntToStr(ADelay));
  end;
end;

function TCoreManager.FetchProxies(out Groups: TProxyGroupArray; out Err: string): Boolean;
var
  Status, I, J, K, Found: Integer;
  Resp, Yaml, GName, NName, Kind: string;

  D, ND: TJSONData;
  Root, PObj, GO, NO: TJSONObject;
  AllArr: TJSONArray;
  P: TProfile;
  CProxy, CGroup, CRule: Integer;
  Order: TStringList;
  Raw: TProxyGroupArray;
  G: TProxyGroup;
  N: TProxyNode;
  Used: TStringList;
  GlobalGroup: TProxyGroup;
  HasGlobal: Boolean;
  Delay: Integer;

  procedure AddToResult(const AG: TProxyGroup);
  var
    N2: Integer;
  begin
    N2 := Length(Groups);
    SetLength(Groups, N2 + 1);
    Groups[N2] := AG;
  end;

begin
  Result := False;
  Err := '';
  SetLength(Groups, 0);
  SetLength(Raw, 0);
  if not ApiCall('GET', '/proxies', '', Status, Resp, 4000) then
  begin
    Err := Resp;
    Exit;
  end;
  if Status <> 200 then
  begin
    Err := '控制接口返回 HTTP ' + IntToStr(Status);
    Exit;
  end;
  try
    D := GetJSON(Resp);
    try
      if not (D is TJSONObject) then
      begin
        Err := '代理数据格式错误。';
        Exit;
      end;
      Root := TJSONObject(D);
      PObj := JObj(Root, 'proxies');
      if PObj = nil then
      begin
        Err := '代理数据为空。';
        Exit;
      end;

      HasGlobal := False;
      FillChar(GlobalGroup, SizeOf(GlobalGroup), 0);

      for I := 0 to PObj.Count - 1 do
      begin
        if not (PObj.Items[I] is TJSONObject) then Continue;
        GName := PObj.Names[I];
        GO := TJSONObject(PObj.Items[I]);
        AllArr := JArr(GO, 'all');
        if AllArr = nil then Continue;
        Kind := JStr(GO, 'type');
        if JBool(GO, 'hidden', False) then Continue;

        if GName = 'GLOBAL' then
        begin
          if FSettings.Mode <> 'global' then Continue;
        end;
        FillChar(G, SizeOf(G), 0);
        G.Name := GName;
        G.Kind := Kind;
        G.Now := JStr(GO, 'now');
        for J := 0 to AllArr.Count - 1 do
        begin
          NName := AllArr.Items[J].AsString;
          FillChar(N, SizeOf(N), 0);
          N.Name := NName;
          N.Kind := '';
          N.Alive := True;
          Delay := 0;
          ND := PObj.Find(NName);
          if ND <> nil then
          begin
            if ND is TJSONObject then
            begin
              NO := TJSONObject(ND);
              N.Kind := JStr(NO, 'type');
              N.Alive := JBool(NO, 'alive', True);
              if N.Kind = 'Direct' then N.Kind := 'DIRECT';
              if N.Kind = 'Reject' then N.Kind := 'REJECT';
              if N.Kind = 'RejectDrop' then N.Kind := 'REJECT-DROP';
              Delay := LastHistoryDelay(NO);
            end;
          end;
          if Delay <= 0 then
            Delay := CachedDelay(NName);
          N.Delay := Delay;
          K := Length(G.Nodes);
          SetLength(G.Nodes, K + 1);
          G.Nodes[K] := N;
        end;
        if GName = 'GLOBAL' then
        begin
          GlobalGroup := G;
          HasGlobal := True;
        end
        else
        begin
          K := Length(Raw);
          SetLength(Raw, K + 1);
          Raw[K] := G;
        end;
      end;

      // Group order from the active profile
      Order := TStringList.Create;
      try
        if CurrentProfileYaml(Yaml, P) then
          AnalyzeYaml(Yaml, CProxy, CGroup, CRule, Order);
        Used := TStringList.Create;
        try
          Used.CaseSensitive := True;
          if (FSettings.Mode = 'global') and HasGlobal then
          begin
            AddToResult(GlobalGroup);
            Used.Add(GlobalGroup.Name);
          end;
          for I := 0 to Order.Count - 1 do
          begin
            if Used.IndexOf(Order[I]) >= 0 then Continue;
            Found := -1;
            for J := 0 to High(Raw) do
              if Raw[J].Name = Order[I] then
              begin
                Found := J;
                Break;
              end;
            if Found >= 0 then
            begin
              AddToResult(Raw[Found]);
              Used.Add(Raw[Found].Name);
            end;
          end;
          for J := 0 to High(Raw) do
            if Used.IndexOf(Raw[J].Name) < 0 then
            begin
              AddToResult(Raw[J]);
              Used.Add(Raw[J].Name);
            end;
        finally
          Used.Free;
        end;
      finally
        Order.Free;
      end;
      Result := True;
    finally
      D.Free;
    end;
  except
    on E: Exception do
    begin
      Err := '解析代理数据失败：' + E.Message;
      Result := False;
    end;
  end;
end;

function TCoreManager.FetchRules(out Rules: TRuleArray; out Err: string): Boolean;
var
  Status, I, N: Integer;
  Resp: string;
  D: TJSONData;
  Root, RO, Extra: TJSONObject;
  Arr: TJSONArray;
  R: TRuleInfo;
begin
  Result := False;
  Err := '';
  SetLength(Rules, 0);
  if not ApiCall('GET', '/rules', '', Status, Resp, 3000) then
  begin
    Err := Resp;
    Exit;
  end;
  if Status <> 200 then
  begin
    Err := '控制接口返回 HTTP ' + IntToStr(Status);
    Exit;
  end;
  try
    D := GetJSON(Resp);
    try
      if not (D is TJSONObject) then
      begin
        Err := '规则数据格式错误。';
        Exit;
      end;
      Root := TJSONObject(D);
      Arr := JArr(Root, 'rules');
      if Arr <> nil then
      begin
        for I := 0 to Arr.Count - 1 do
        begin
          if not (Arr.Items[I] is TJSONObject) then Continue;
          RO := TJSONObject(Arr.Items[I]);
          FillChar(R, SizeOf(R), 0);
          R.Index := Integer(JInt(RO, 'index', I));
          R.RuleType := JStr(RO, 'type');
          R.Payload := JStr(RO, 'payload');
          R.Proxy := JStr(RO, 'proxy');
          Extra := JObj(RO, 'extra');
          R.HitCount := JInt(Extra, 'hitCount', 0);
          N := Length(Rules);
          SetLength(Rules, N + 1);
          Rules[N] := R;
        end;
      end;
      Result := True;
    finally
      D.Free;
    end;
  except
    on E: Exception do
    begin
      Err := '解析规则数据失败：' + E.Message;
      Result := False;
    end;
  end;
end;

function TCoreManager.SelectProxy(const GroupName, NodeName: string; out Err: string): Boolean;
var
  Status: Integer;
  Resp, Body: string;
  O: TJSONObject;
begin
  Result := False;
  Err := '';
  O := TJSONObject.Create;
  try
    O.Add('name', NodeName);
    Body := O.AsJSON;
  finally
    O.Free;
  end;
  if not ApiCall('PUT', '/proxies/' + UrlEncode(GroupName), Body, Status, Resp, 4000) then
  begin
    Err := '无法连接核心控制接口：' + Resp;
    Exit;
  end;
  if (Status = 204) or (Status = 200) then
  begin
    Result := True;
    Exit;
  end;
  Err := '切换节点失败（HTTP ' + IntToStr(Status) + '）：' + Trim(Resp);
end;

function TCoreManager.SetMode(const Mode: string; out Err: string): Boolean;
var
  Status: Integer;
  Resp, Body, M: string;
  O: TJSONObject;
begin
  Result := False;
  Err := '';
  M := LowerCase(Trim(Mode));
  if not ValidMode(M) then
  begin
    Err := '无效的运行模式。';
    Exit;
  end;
  O := TJSONObject.Create;
  try
    O.Add('mode', M);
    Body := O.AsJSON;
  finally
    O.Free;
  end;
  if not ApiCall('PATCH', '/configs', Body, Status, Resp, 4000) then
  begin
    Err := '无法连接核心控制接口：' + Resp;
    Exit;
  end;
  if (Status = 204) or (Status = 200) then
  begin
    FSettings.Mode := M;
    SaveSettings;
    Result := True;
    Exit;
  end;
  Err := '切换模式失败（HTTP ' + IntToStr(Status) + '）：' + Trim(Resp);
end;

function TCoreManager.RunBinaryTest(const ConfigFile: string; out Output: string; TimeoutMs: Integer): Boolean;
var
  P: TProcess;
  S: string;
  N: Integer;
  Deadline: QWord;
begin
  Result := False;
  Output := '';
  P := TProcess.Create(nil);
  try
    P.Executable := FCorePath;
    P.CurrentDirectory := FWorkDir;
    P.Parameters.Add('-t');
    P.Parameters.Add('-c');
    P.Parameters.Add(ConfigFile);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    try
      P.Execute;
    except
      on E: Exception do
      begin
        Output := '无法运行核心进行配置校验：' + E.Message;
        Exit;
      end;
    end;
    Deadline := GetTickCount64 + QWord(TimeoutMs);
    while P.Running and (GetTickCount64 < Deadline) do
      Sleep(30);
    if P.Running then
    begin
      P.Terminate(0);
      P.WaitOnExit(1000);
      Result := False;
      Output := '配置校验超时。';
      Exit;
    end;
    P.WaitOnExit(1000);
    Result := P.ExitStatus = 0;
    N := P.Output.NumBytesAvailable;
    if N > 0 then
    begin
      SetLength(S, N);
      P.Output.ReadBuffer(S[1], N);
      Output := S;
    end;
  finally
    P.Free;
  end;
end;

function TCoreManager.TestProfileYaml(const YAML: string; out Output: string): Boolean;
var
  TmpFile: string;
begin
  Result := False;
  Output := '';
  if Trim(YAML) = '' then
  begin
    Output := '配置内容为空。';
    Exit;
  end;
  ForceDirectories(IncludeTrailingPathDelimiter(FDataDir) + 'temp');
  TmpFile := IncludeTrailingPathDelimiter(FDataDir) + 'temp\validate.yaml';
  if not WriteFileText(TmpFile, StringReplace(YAML, #13#10, #10, [rfReplaceAll])) then
  begin
    Output := '无法写入临时校验文件。';
    Exit;
  end;
  try
    Result := RunBinaryTest(TmpFile, Output, 25000);
  finally
    SysUtils.DeleteFile(TmpFile);
  end;
end;

function TCoreManager.DownloadFile(const Url, DestPath: string; out Err: string): Boolean;
var
  P: TProcess;
  Curl, OutTxt: string;
  N: Integer;
begin
  Result := False;
  Err := '';
  Curl := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\curl.exe';
  if not FileExists(Curl) then Curl := 'curl.exe';
  if FileExists(DestPath) then SysUtils.DeleteFile(DestPath);
  P := TProcess.Create(nil);
  try
    P.Executable := Curl;
    P.Parameters.Add('-fsSL');
    P.Parameters.Add('--connect-timeout');
    P.Parameters.Add('15');
    P.Parameters.Add('--max-time');
    P.Parameters.Add('90');
    P.Parameters.Add('-A');
    P.Parameters.Add('clash.meta');
    P.Parameters.Add('-o');
    P.Parameters.Add(DestPath);
    P.Parameters.Add(Url);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    try
      P.Execute;
    except
      on E: Exception do
      begin
        Err := '无法启动下载工具：' + E.Message;
        Exit;
      end;
    end;
    if not P.WaitOnExit(100000) then
    begin
      P.Terminate(0);
      Err := '下载超时。';
      Exit;
    end;
    N := P.Output.NumBytesAvailable;
    OutTxt := '';
    if N > 0 then
    begin
      SetLength(OutTxt, N);
      P.Output.ReadBuffer(OutTxt[1], N);
    end;
    if P.ExitStatus <> 0 then
    begin
      OutTxt := Trim(OutTxt);
      if OutTxt = '' then OutTxt := 'curl 退出码 ' + IntToStr(P.ExitStatus);
      Err := '下载失败：' + OutTxt;
      Exit;
    end;
    if not FileExists(DestPath) then
    begin
      Err := '下载完成但未找到文件。';
      Exit;
    end;
    Result := True;
  finally
    P.Free;
  end;
end;

function TCoreManager.IsSystemProxyOn: Boolean;
var
  Reg: TRegistry;
  Enabled: Boolean;
  Server: string;
  Needle1, Needle2: string;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if not Reg.OpenKeyReadOnly(RegInetSettings) then Exit;
    Enabled := False;
    Server := '';
    try
      Enabled := Reg.ReadInteger('ProxyEnable') <> 0;
    except
      Enabled := False;
    end;
    try
      Server := Reg.ReadString('ProxyServer');
    except
      Server := '';
    end;
    Needle1 := '127.0.0.1:' + IntToStr(FSettings.MixedPort);
    Needle2 := 'localhost:' + IntToStr(FSettings.MixedPort);
    Result := Enabled and ((Pos(Needle1, Server) > 0) or (Pos(Needle2, Server) > 0));
  finally
    Reg.Free;
  end;
end;

function TCoreManager.SetSystemProxy(Enable: Boolean; out Err: string): Boolean;
var
  Reg: TRegistry;
  AlreadyOn: Boolean;
  PrevEnabled, PrevServer, PrevOverride: string;
  PrevEnabledInt: Integer;
begin
  Result := False;
  Err := '';
  Reg := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    Reg.LazyWrite := False;
    if not Reg.OpenKey(RegInetSettings, True) then
    begin
      Err := '无法打开系统代理注册表项。';
      Exit;
    end;
    try
      if Enable then
      begin
        // Remember the previous Windows proxy configuration so it can be restored.
        PrevEnabledInt := 0;
        PrevServer := '';
        PrevOverride := '';
        try
          PrevEnabledInt := Reg.ReadInteger('ProxyEnable');
        except
          PrevEnabledInt := 0;
        end;
        try
          if Reg.ValueExists('ProxyServer') then PrevServer := Reg.ReadString('ProxyServer');
        except
          PrevServer := '';
        end;
        try
          if Reg.ValueExists('ProxyOverride') then PrevOverride := Reg.ReadString('ProxyOverride');
        except
          PrevOverride := '';
        end;
        AlreadyOn := (PrevEnabledInt <> 0) and
          ((Pos('127.0.0.1:' + IntToStr(FSettings.MixedPort), PrevServer) > 0) or
           (Pos('localhost:' + IntToStr(FSettings.MixedPort), PrevServer) > 0));
        if not AlreadyOn then
        begin
          FSettings.PrevProxyValid := True;
          FSettings.PrevProxyEnable := PrevEnabledInt;
          FSettings.PrevProxyServer := PrevServer;
          FSettings.PrevProxyOverride := PrevOverride;
          SaveSettings;
        end;
        Reg.WriteInteger('ProxyEnable', 1);
        Reg.WriteString('ProxyServer', '127.0.0.1:' + IntToStr(FSettings.MixedPort));
        Reg.WriteString('ProxyOverride', '<local>');
      end
      else
      begin
        if FSettings.PrevProxyValid then
        begin
          Reg.WriteInteger('ProxyEnable', FSettings.PrevProxyEnable);
          Reg.WriteString('ProxyServer', FSettings.PrevProxyServer);
          Reg.WriteString('ProxyOverride', FSettings.PrevProxyOverride);
          FSettings.PrevProxyValid := False;
          FSettings.PrevProxyEnable := 0;
          FSettings.PrevProxyServer := '';
          FSettings.PrevProxyOverride := '';
          SaveSettings;
        end
        else
          Reg.WriteInteger('ProxyEnable', 0);
      end;
      Result := True;
    except
      on E: Exception do
      begin
        Err := '设置系统代理失败：' + E.Message;
        Result := False;
      end;
    end;
  finally
    Reg.Free;
  end;
  if Result then
  begin
    InternetSetOption(nil, INTERNET_OPTION_SETTINGS_CHANGED, nil, 0);
    InternetSetOption(nil, INTERNET_OPTION_REFRESH, nil, 0);
  end;
end;

function TCoreManager.IsAutoRunOn: Boolean;
var
  Reg: TRegistry;
  V: string;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if not Reg.OpenKeyReadOnly(RegRun) then Exit;
    try
      V := Reg.ReadString(APP_NAME);
      Result := V <> '';
    except
      Result := False;
    end;
  finally
    Reg.Free;
  end;
end;

function TCoreManager.SetAutoRun(Enable: Boolean; out Err: string): Boolean;
var
  Reg: TRegistry;
  Exe: string;
begin
  Result := False;
  Err := '';
  Reg := TRegistry.Create(KEY_READ or KEY_WRITE);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    Reg.LazyWrite := False;
    if not Reg.OpenKey(RegRun, True) then
    begin
      Err := '无法打开开机启动注册表项。';
      Exit;
    end;
    try
      if Enable then
      begin
        Exe := ParamStr(0);
        Reg.WriteString(APP_NAME, '"' + Exe + '"');
      end
      else if Reg.ValueExists(APP_NAME) then
        Reg.DeleteValue(APP_NAME);
      Result := True;
    except
      on E: Exception do
      begin
        Err := '设置开机启动失败：' + E.Message;
        Result := False;
      end;
    end;
  finally
    Reg.Free;
  end;
end;

function TCoreManager.StartDelayTests(const Names: TStrings): Boolean;
begin
  FDelay.Configure(FSettings.ControllerPort, FSettings.Secret, FSettings.TestUrl, 5000);
  Result := FDelay.Start(Names);
end;

function TCoreManager.DelayTesting: Boolean;
begin
  Result := FDelay.Testing;
end;

function TCoreManager.TakeDelayResult(out AName: string; out ADelay: Integer; out AOK: Boolean): Boolean;
begin
  Result := FDelay.TakeResult(AName, ADelay, AOK);
  if Result then
  begin
    if AOK then CacheDelay(AName, ADelay) else CacheDelay(AName, -1);
  end;
end;

procedure TCoreManager.CancelDelayTests;
begin
  FDelay.Cancel;
end;

end.
