unit uprofilejob;

{$mode objfpc}{$H+}
{$codepage utf8}

{ Background subscription job: downloads a remote YAML and validates it with
  "concord -t" without blocking the UI thread. All mutable state is guarded by a
  lock and polled by the main form's task timer. Supports cooperative cancel by
  terminating the currently running child process.

  The download strategy mirrors FlClash:
    * use the Clash/Verge compatible User-Agent (configurable) and retry with
      fallback user agents when a server rejects or returns a non-config body;
    * download through the running local mixed proxy when the core is active
      (except for loopback hosts), falling back to a direct connection;
    * accept gzip / zlib transfer compression (labelled or unlabelled);
    * decode Base64-wrapped Clash YAML responses. }

interface

uses
  Classes, SysUtils, Process, SyncObjs, Math, uutil, ucore;

type
  TProfileJobStage = (pjsPrepare, pjsDownloading, pjsReading, pjsValidating,
    pjsFinished, pjsFailed, pjsCancelled);

  TProfileJob = class(TThread)
  private
    FURL: string;
    FDestFile: string;
    FCorePath: string;
    FWorkDir: string;
    FProxyPort: Integer;
    FPreferredUA: string;
    FUserAgents: TStringList;
    FProxyAllowed: Boolean;
    FLock: TCriticalSection;
    FStage: TProfileJobStage;
    FDetail: string;
    FError: string;
    FYAML: string;
    FTrafficValid: Boolean;
    FTrafficUpload: Int64;
    FTrafficDownload: Int64;
    FTrafficTotal: Int64;
    FTrafficExpire: Int64;
    FCancelled: Boolean;
    FProcess: TProcess;
    procedure SetStage(AStage: TProfileJobStage; const ADetail: string);
    procedure FailWith(const AErr: string);
    procedure ParseSubscriptionHeaders(const HeaderFile: string);
    function CancelRequested: Boolean;
    procedure AttachProcess(P: TProcess);
    procedure DetachProcess(P: TProcess);
    function FindCurl: string;
    function BuildUserAgents: TStringList;
    function RunCurl(const AUserAgent: string; UseProxy: Boolean; out AErr: string; out AExitCode: Integer): Boolean;
    function RunValidate(out AOut: string): Boolean;
    function RunPowerShell(const Script: string; ATimeoutMs: Integer; out AOut: string): Boolean;
    function TryDecompressFile(out AErr: string): Boolean;
    function NormalizePayload(var AYaml: string; out AErr: string): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AURL, ADestFile, ACorePath, AWorkDir: string;
      AProxyPort: Integer; const APreferredUA: string);
    destructor Destroy; override;
    procedure Cancel;
    function GetState(out AStage: TProfileJobStage; out ADetail, AError: string;
      out ACancelled: Boolean): Boolean;
    function GetYAML: string;
    function GetTrafficInfo(out AValid: Boolean; out AUpload, ADownload, ATotal, AExpire: Int64): Boolean;
  end;

implementation

const
  UA_CLASH_VERGE = 'clash-verge/v2.4.2';
  UA_CLASH_FOR_WINDOWS = 'ClashforWindows/0.19.23';
  UA_BROWSER = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  MaxDownloadBytes = 128 * 1024 * 1024;
  DownloadTimeoutSec = 60;
  ConnectTimeoutSec = 12;

function PsQuote(const S: string): string;
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function ParseInt64Value(const S: string; out V: Int64): Boolean;
var
  T: string;
begin
  T := Trim(S);
  if (Length(T) >= 2) and
    (((T[1] = '"') and (T[Length(T)] = '"')) or ((T[1] = '''') and (T[Length(T)] = ''''))) then
    T := Trim(Copy(T, 2, Length(T) - 2));
  Result := TryStrToInt64(T, V);
end;

function UrlHost(const Url: string): string;
var
  U: string;
  P: Integer;
begin
  Result := '';
  U := Trim(Url);
  P := Pos('://', U);
  if P > 0 then U := Copy(U, P + 3, MaxInt);
  P := Pos('@', U);
  if P > 0 then U := Copy(U, P + 1, MaxInt);
  P := Length(U) + 1;
  if Pos('/', U) > 0 then P := Min(P, Pos('/', U));
  if Pos('?', U) > 0 then P := Min(P, Pos('?', U));
  if Pos('#', U) > 0 then P := Min(P, Pos('#', U));
  U := LowerCase(Copy(U, 1, P - 1));
  if (U <> '') and (U[1] = '[') then
  begin
    P := Pos(']', U);
    if P > 0 then U := Copy(U, 2, P - 2);
  end
  else
  begin
    P := Pos(':', U);
    if P > 0 then U := Copy(U, 1, P - 1);
  end;
  Result := U;
end;

function IsLoopbackHost(const Host: string): Boolean;
begin
  Result := (Host = 'localhost') or (Host = '::1') or (Host = '0.0.0.0') or
    (Host = '127.0.0.1') or StrStartsWith(Host, '127.');
end;

function FileSizeOf(const Path: string): Int64;
var
  FS: TFileStream;
begin
  Result := 0;
  if not FileExists(Path) then Exit;
  try
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      Result := FS.Size;
    finally
      FS.Free;
    end;
  except
    Result := 0;
  end;
end;

function FileHead2(const Path: string; out B0, B1: Byte): Boolean;
var
  FS: TFileStream;
  Buf: array[0..1] of Byte;
begin
  Result := False;
  B0 := 0;
  B1 := 0;
  if not FileExists(Path) then Exit;
  try
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size < 2 then Exit;
      FS.ReadBuffer(Buf, 2);
      B0 := Buf[0];
      B1 := Buf[1];
      Result := True;
    finally
      FS.Free;
    end;
  except
    Result := False;
  end;
end;

function Base64Val(C: Char): Integer;
begin
  case C of
    'A'..'Z': Result := Ord(C) - Ord('A');
    'a'..'z': Result := Ord(C) - Ord('a') + 26;
    '0'..'9': Result := Ord(C) - Ord('0') + 52;
    '+', '-': Result := 62;
    '/', '_': Result := 63;
  else
    Result := -1;
  end;
end;

function TryDecodeBase64(const S: string; out Decoded: string): Boolean;
var
  Clean: string;
  I, V, Bits: Integer;
  Buf: Cardinal;
begin
  Result := False;
  Decoded := '';
  Clean := '';
  for I := 1 to Length(S) do
    if not (S[I] in [#9, #10, #13, ' ']) then
      Clean := Clean + S[I];
  if (Length(Clean) < 16) or (Pos('=', Clean) > 0) and (Pos('=', Clean) < Length(Clean) - 2) then
    Exit;
  while (Length(Clean) mod 4) <> 0 do
    Clean := Clean + '=';
  Bits := 0;
  Buf := 0;
  I := 1;
  while I <= Length(Clean) do
  begin
    if Clean[I] = '=' then Break;
    V := Base64Val(Clean[I]);
    if V < 0 then
    begin
      Decoded := '';
      Exit;
    end;
    Buf := (Buf shl 6) or Cardinal(V);
    Inc(Bits, 6);
    if Bits >= 8 then
    begin
      Dec(Bits, 8);
      Decoded := Decoded + Chr((Buf shr Bits) and $FF);
    end;
    Inc(I);
  end;
  Result := Decoded <> '';
end;

function LooksLikeClashYaml(const S: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Copy(S, 1, 200000));
  Result := (Pos('proxies:', L) > 0) or (Pos('proxy-groups:', L) > 0) or
    (Pos('proxy-providers:', L) > 0) or (Pos('rules:', L) > 0) or
    (Pos('mixed-port:', L) > 0) or (Pos('external-controller:', L) > 0) or
    (Pos('port:', L) > 0);
end;

function LooksLikeHtml(const S: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(Copy(S, 1, 512)));
  Result := StrStartsWith(L, '<!doctype') or StrStartsWith(L, '<html') or
    StrStartsWith(L, '<head') or StrStartsWith(L, '<body') or
    StrStartsWith(L, '<?xml');
end;

function LooksLikeShareLinks(const S: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Copy(S, 1, 4000));
  Result := (Pos('vmess://', L) > 0) or (Pos('vless://', L) > 0) or
    (Pos('ss://', L) > 0) or (Pos('ssr://', L) > 0) or
    (Pos('trojan://', L) > 0) or (Pos('hysteria2://', L) > 0) or
    (Pos('hysteria://', L) > 0) or (Pos('tuic://', L) > 0) or
    (Pos('anytls://', L) > 0);
end;

{ ---------------- TProfileJob ---------------- }

constructor TProfileJob.Create(const AURL, ADestFile, ACorePath, AWorkDir: string;
  AProxyPort: Integer; const APreferredUA: string);
begin
  inherited Create(True); // create suspended; caller invokes Start
  FreeOnTerminate := False;
  FURL := Trim(AURL);
  FDestFile := ADestFile;
  FCorePath := ACorePath;
  FWorkDir := AWorkDir;
  FProxyPort := AProxyPort;
  FPreferredUA := Trim(APreferredUA);
  FProxyAllowed := (AProxyPort > 0) and (not IsLoopbackHost(UrlHost(FURL)));
  FLock := TCriticalSection.Create;
  FStage := pjsPrepare;
  FDetail := '准备任务…';
  FError := '';
  FYAML := '';
  FTrafficValid := False;
  FTrafficUpload := 0;
  FTrafficDownload := 0;
  FTrafficTotal := 0;
  FTrafficExpire := 0;
  FCancelled := False;
  FProcess := nil;
  FUserAgents := BuildUserAgents;
end;

destructor TProfileJob.Destroy;
begin
  if not Finished then
  begin
    Cancel;
    WaitFor;
  end;
  SysUtils.DeleteFile(FDestFile + '.headers');
  FUserAgents.Free;
  FLock.Free;
  inherited Destroy;
end;

function TProfileJob.BuildUserAgents: TStringList;
  procedure AddUnique(const UA: string);
  begin
    if (Trim(UA) <> '') and (Result.IndexOf(Trim(UA)) < 0) then
      Result.Add(Trim(UA));
  end;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := False;
  AddUnique(FPreferredUA);
  AddUnique(UA_CLASH_VERGE);
  AddUnique(UA_CLASH_FOR_WINDOWS);
  AddUnique(UA_BROWSER);
end;

procedure TProfileJob.SetStage(AStage: TProfileJobStage; const ADetail: string);
begin
  FLock.Enter;
  try
    FStage := AStage;
    FDetail := ADetail;
  finally
    FLock.Leave;
  end;
end;

procedure TProfileJob.FailWith(const AErr: string);
begin
  FLock.Enter;
  try
    FStage := pjsFailed;
    FDetail := '任务失败';
    if AErr <> '' then FError := AErr else FError := '未知错误';
  finally
    FLock.Leave;
  end;
end;

function TProfileJob.CancelRequested: Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled;
  finally
    FLock.Leave;
  end;
end;

procedure TProfileJob.AttachProcess(P: TProcess);
begin
  FLock.Enter;
  try
    FProcess := P;
  finally
    FLock.Leave;
  end;
end;

procedure TProfileJob.DetachProcess(P: TProcess);
begin
  FLock.Enter;
  try
    if FProcess = P then FProcess := nil;
  finally
    FLock.Leave;
  end;
end;

procedure TProfileJob.Cancel;
begin
  FLock.Enter;
  try
    FCancelled := True;
    if FProcess <> nil then
    begin
      try
        if FProcess.Running then
        begin
          FProcess.Terminate(0);
          FProcess.WaitOnExit(800);
        end;
      except
        // The worker owns and frees the process object; ignore races here.
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TProfileJob.FindCurl: string;
begin
  Result := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\curl.exe';
  if not FileExists(Result) then Result := 'curl.exe';
end;

procedure TProfileJob.ParseSubscriptionHeaders(const HeaderFile: string);
var
  Txt, L, Val, Pair, Key, K, V: string;
  Lines: TStringList;
  I, P: Integer;
  IV: Int64;
  Valid: Boolean;
  Upl, Dnl, Tot, Exp: Int64;
begin
  Valid := False;
  Upl := 0;
  Dnl := 0;
  Tot := 0;
  Exp := 0;
  if FileExists(HeaderFile) and ReadFileText(HeaderFile, Txt) then
  begin
    Lines := TStringList.Create;
    try
      Lines.Text := StringReplace(Txt, #13#10, #10, [rfReplaceAll]);
      Lines.Text := StringReplace(Lines.Text, #13, #10, [rfReplaceAll]);
      for I := 0 to Lines.Count - 1 do
      begin
        L := Lines[I];
        if (Length(L) >= 5) and (Copy(L, 1, 5) = 'HTTP/') then
        begin
          Valid := False;
          Upl := 0;
          Dnl := 0;
          Tot := 0;
          Exp := 0;
          Continue;
        end;
        P := Pos(':', L);
        if P <= 0 then Continue;
        Key := LowerCase(Trim(Copy(L, 1, P - 1)));
        if Key <> 'subscription-userinfo' then Continue;
        Val := StringReplace(Copy(L, P + 1, MaxInt), ',', ';', [rfReplaceAll]);
        while Val <> '' do
        begin
          P := Pos(';', Val);
          if P > 0 then
          begin
            Pair := Copy(Val, 1, P - 1);
            Delete(Val, 1, P);
          end
          else
          begin
            Pair := Val;
            Val := '';
          end;
          Pair := Trim(Pair);
          P := Pos('=', Pair);
          if P <= 0 then Continue;
          K := LowerCase(Trim(Copy(Pair, 1, P - 1)));
          V := Trim(Copy(Pair, P + 1, MaxInt));
          if not ParseInt64Value(V, IV) then Continue;
          if IV < 0 then IV := 0;
          if K = 'upload' then
          begin
            Upl := IV;
            Valid := True;
          end
          else if K = 'download' then
          begin
            Dnl := IV;
            Valid := True;
          end
          else if K = 'total' then
          begin
            Tot := IV;
            Valid := True;
          end
          else if K = 'expire' then
          begin
            Exp := IV;
            Valid := True;
          end;
        end;
      end;
    finally
      Lines.Free;
    end;
  end;
  FLock.Enter;
  try
    FTrafficValid := Valid;
    FTrafficUpload := Upl;
    FTrafficDownload := Dnl;
    FTrafficTotal := Tot;
    FTrafficExpire := Exp;
  finally
    FLock.Leave;
  end;
end;

function ReadProcessOutput(P: TProcess): string;
var
  N: Integer;
begin
  Result := '';
  try
    N := P.Output.NumBytesAvailable;
    if N > 0 then
    begin
      SetLength(Result, N);
      P.Output.ReadBuffer(Result[1], N);
    end;
  except
    Result := '';
  end;
end;

function TProfileJob.RunCurl(const AUserAgent: string; UseProxy: Boolean; out AErr: string; out AExitCode: Integer): Boolean;
var
  P: TProcess;
  OutTxt, HdrFile: string;
begin
  Result := False;
  AErr := '';
  AExitCode := 0;
  if CancelRequested then
  begin
    AErr := '已取消';
    Exit;
  end;
  HdrFile := FDestFile + '.headers';
  SysUtils.DeleteFile(FDestFile);
  SysUtils.DeleteFile(HdrFile);
  P := TProcess.Create(nil);
  try
    P.Executable := FindCurl;
    P.Parameters.Add('-fsSL');
    // Do not pass --compressed: older bundled libcurl builds (e.g. Windows 7 /
    // Server 2008 R2) report "option --compressed: the installed libcurl
    // version doesn't support this". Without Accept-Encoding the server sends
    // an uncompressed body; compressed responses are still handled by
    // TryDecompressFile after download.
    P.Parameters.Add('--connect-timeout');
    P.Parameters.Add(IntToStr(ConnectTimeoutSec));
    P.Parameters.Add('--max-time');
    P.Parameters.Add(IntToStr(DownloadTimeoutSec));
    P.Parameters.Add('--retry');
    P.Parameters.Add('1');
    P.Parameters.Add('--max-filesize');
    P.Parameters.Add(IntToStr(MaxDownloadBytes));
    P.Parameters.Add('-A');
    P.Parameters.Add(AUserAgent);
    if UseProxy then
    begin
      P.Parameters.Add('-x');
      P.Parameters.Add('http://127.0.0.1:' + IntToStr(FProxyPort));
    end
    else
    begin
      // Ignore any http_proxy / https_proxy environment variables for direct attempts.
      P.Parameters.Add('--noproxy');
      P.Parameters.Add('*');
    end;
    P.Parameters.Add('-D');
    P.Parameters.Add(HdrFile);
    P.Parameters.Add('-o');
    P.Parameters.Add(FDestFile);
    P.Parameters.Add(FURL);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    AttachProcess(P);
    try
      try
        P.Execute;
      except
        on E: Exception do
        begin
          AErr := '无法启动下载工具：' + E.Message;
          AExitCode := -1;
          Exit;
        end;
      end;
      while P.Running do
      begin
        if CancelRequested then
        begin
          P.Terminate(0);
          Break;
        end;
        Sleep(25);
      end;
      P.WaitOnExit(1500);
    finally
      DetachProcess(P);
    end;

    if CancelRequested then
    begin
      AErr := '已取消';
      Exit;
    end;

    OutTxt := Trim(ReadProcessOutput(P));
    AExitCode := P.ExitStatus;
    if P.ExitStatus <> 0 then
    begin
      if OutTxt = '' then OutTxt := 'curl 退出码 ' + IntToStr(P.ExitStatus);
      AErr := OutTxt;
      Exit;
    end;
    if not FileExists(FDestFile) then
    begin
      AErr := '下载完成但未找到临时文件。';
      Exit;
    end;
    ParseSubscriptionHeaders(HdrFile);
    SysUtils.DeleteFile(HdrFile);
    Result := True;
  finally
    P.Free;
  end;
end;

function TProfileJob.RunPowerShell(const Script: string; ATimeoutMs: Integer; out AOut: string): Boolean;
var
  P: TProcess;
  PS: string;
  Deadline: QWord;
  TimedOut: Boolean;
begin
  Result := False;
  AOut := '';
  if CancelRequested then Exit;
  PS := SysUtils.GetEnvironmentVariable('SystemRoot') + '\System32\WindowsPowerShell\v1.0\powershell.exe';
  if not FileExists(PS) then PS := 'powershell.exe';
  P := TProcess.Create(nil);
  TimedOut := False;
  try
    P.Executable := PS;
    P.Parameters.Add('-NoProfile');
    P.Parameters.Add('-NonInteractive');
    P.Parameters.Add('-ExecutionPolicy');
    P.Parameters.Add('Bypass');
    P.Parameters.Add('-Command');
    P.Parameters.Add(Script);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    AttachProcess(P);
    try
      try
        P.Execute;
      except
        on E: Exception do
        begin
          AOut := E.Message;
          Exit;
        end;
      end;
      Deadline := GetTickCount64 + QWord(ATimeoutMs);
      while P.Running do
      begin
        if CancelRequested then
        begin
          P.Terminate(0);
          Break;
        end;
        if GetTickCount64 > Deadline then
        begin
          TimedOut := True;
          P.Terminate(0);
          Break;
        end;
        Sleep(25);
      end;
      P.WaitOnExit(1500);
    finally
      DetachProcess(P);
    end;
    if CancelRequested then Exit;
    AOut := Trim(ReadProcessOutput(P));
    if TimedOut then
    begin
      AOut := '解压超时';
      Exit;
    end;
    Result := P.ExitStatus = 0;
  finally
    P.Free;
  end;
end;

function TProfileJob.TryDecompressFile(out AErr: string): Boolean;
var
  B0, B1, B2, B3: Byte;
  FS: TFileStream;
  Head: array[0..3] of Byte;
  UnzFile, Script, OutTxt: string;
begin
  Result := True;
  AErr := '';
  if not FileHead2(FDestFile, B0, B1) then Exit;
  // gzip (1F 8B) or zlib (78 xx with valid header checksum)
  B2 := 0;
  B3 := 0;
  try
    FS := TFileStream.Create(FDestFile, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size >= 4 then
        FS.ReadBuffer(Head, 4);
    finally
      FS.Free;
    end;
    B2 := Head[2];
    B3 := Head[3];
  except
  end;
  if (B0 = $1F) and (B1 = $8B) then
  begin
    UnzFile := FDestFile + '.unz';
    SysUtils.DeleteFile(UnzFile);
    Script :=
      'Add-Type -AssemblyName System.IO.Compression; ' +
      '$in=[IO.File]::OpenRead(' + PsQuote(FDestFile) + '); ' +
      '$out=[IO.File]::Create(' + PsQuote(UnzFile) + '); ' +
      '$z=New-Object IO.Compression.GZipStream($in,[IO.Compression.CompressionMode]::Decompress); ' +
      '$z.CopyTo($out); $z.Close(); $out.Close(); $in.Close()';
  end
  else if (B0 = $78) and (((Integer(B0) shl 8) + B1) mod 31 = 0) and (FileSizeOf(FDestFile) > 8) then
  begin
    UnzFile := FDestFile + '.unz';
    SysUtils.DeleteFile(UnzFile);
    Script :=
      'Add-Type -AssemblyName System.IO.Compression; ' +
      '$all=[IO.File]::ReadAllBytes(' + PsQuote(FDestFile) + '); ' +
      '$ms=[IO.MemoryStream]::new($all,2,$all.Length-6); ' +
      '$z=New-Object IO.Compression.DeflateStream($ms,[IO.Compression.CompressionMode]::Decompress); ' +
      '$out=[IO.File]::Create(' + PsQuote(UnzFile) + '); ' +
      '$z.CopyTo($out); $z.Close(); $out.Close(); $ms.Close()';
  end
  else
    Exit; // not compressed -> nothing to do

  if not RunPowerShell(Script, 20000, OutTxt) then
  begin
    SysUtils.DeleteFile(UnzFile);
    if OutTxt = '' then OutTxt := '无法解压响应内容';
    AErr := '解压订阅响应失败：' + OutTxt;
    Exit(False);
  end;
  if (not FileExists(UnzFile)) or (FileSizeOf(UnzFile) <= 0) then
  begin
    SysUtils.DeleteFile(UnzFile);
    AErr := '解压订阅响应失败：输出为空。';
    Exit(False);
  end;
  SysUtils.DeleteFile(FDestFile);
  if not SysUtils.RenameFile(UnzFile, FDestFile) then
  begin
    SysUtils.DeleteFile(UnzFile);
    AErr := '无法替换解压后的配置临时文件。';
    Exit(False);
  end;
end;

function TProfileJob.NormalizePayload(var AYaml: string; out AErr: string): Boolean;
var
  Raw, Decoded: string;
begin
  Result := False;
  AErr := '';
  if not TryDecompressFile(AErr) then Exit;
  if not ReadFileText(FDestFile, Raw) then
  begin
    AErr := '读取下载内容失败。';
    Exit;
  end;
  Raw := TrimBOM(Raw);
  if Trim(Raw) = '' then
  begin
    AErr := '服务器返回了空内容。';
    Exit;
  end;
  if LooksLikeHtml(Raw) then
  begin
    AErr := '服务器返回的是网页（HTML）而不是订阅配置。请检查链接是否有效或过期，或更换订阅 User-Agent 后重试。';
    Exit;
  end;

  AYaml := Raw;
  if not LooksLikeClashYaml(AYaml) then
  begin
    // Some providers wrap the YAML document in Base64.
    if TryDecodeBase64(Raw, Decoded) then
    begin
      Decoded := TrimBOM(Decoded);
      if LooksLikeClashYaml(Decoded) then
        AYaml := Decoded
      else if LooksLikeShareLinks(Decoded) then
      begin
        AErr := '该链接返回的是 Base64 节点分享链接，而不是 Clash/Concord YAML 配置。请在订阅服务商处选择 Clash 订阅格式，或更换 User-Agent 后重试。';
        Exit;
      end;
    end;
  end;
  Result := True;
end;

function TProfileJob.RunValidate(out AOut: string): Boolean;
var
  P: TProcess;
  OutTxt: string;
  Deadline: QWord;
  TimedOut: Boolean;
begin
  Result := False;
  AOut := '';
  if CancelRequested then Exit;
  P := TProcess.Create(nil);
  TimedOut := False;
  try
    P.Executable := FCorePath;
    P.CurrentDirectory := FWorkDir;
    P.Parameters.Add('-t');
    P.Parameters.Add('-c');
    P.Parameters.Add(FDestFile);
    P.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    AttachProcess(P);
    try
      try
        P.Execute;
      except
        on E: Exception do
        begin
          AOut := '无法运行核心校验配置：' + E.Message;
          Exit;
        end;
      end;
      Deadline := GetTickCount64 + 30000;
      while P.Running do
      begin
        if CancelRequested then
        begin
          P.Terminate(0);
          Break;
        end;
        if GetTickCount64 > Deadline then
        begin
          TimedOut := True;
          P.Terminate(0);
          Break;
        end;
        Sleep(25);
      end;
      P.WaitOnExit(1500);
    finally
      DetachProcess(P);
    end;

    if CancelRequested then
    begin
      AOut := '已取消';
      Exit;
    end;
    if TimedOut then
    begin
      AOut := '配置校验超时。';
      Exit;
    end;

    OutTxt := ReadProcessOutput(P);
    AOut := OutTxt;
    Result := P.ExitStatus = 0;
  finally
    P.Free;
  end;
end;

procedure TProfileJob.Execute;
var
  Yaml, OutTxt, Err, LastErr: string;
  IA, IT, CurlExit: Integer;
  UseProxy: Boolean;
  Transports: array[0..1] of Boolean;
  TransportCount: Integer;
  Validated, StopRetries: Boolean;
begin
  try
    try
      if CancelRequested then
      begin
        SetStage(pjsCancelled, '已取消');
        Exit;
      end;

      if FProxyAllowed then
      begin
        Transports[0] := True;
        Transports[1] := False;
        TransportCount := 2;
      end
      else
      begin
        Transports[0] := False;
        Transports[1] := False;
        TransportCount := 1;
      end;

      LastErr := '';
      Validated := False;
      StopRetries := False;
      for IA := 0 to FUserAgents.Count - 1 do
      begin
        if StopRetries then Break;
        for IT := 0 to TransportCount - 1 do
        begin
          if CancelRequested then
          begin
            SetStage(pjsCancelled, '已取消');
            Exit;
          end;
          UseProxy := Transports[IT];

          if UseProxy then
            SetStage(pjsDownloading, '正在通过本机代理下载订阅配置…')
          else
            SetStage(pjsDownloading, '正在下载订阅配置…');

          CurlExit := 0;
          if not RunCurl(FUserAgents[IA], UseProxy, Err, CurlExit) then
          begin
            if CancelRequested then
            begin
              SetStage(pjsCancelled, '已取消');
              Exit;
            end;
            LastErr := '下载失败：' + Err;
            // A failed direct attempt with a network-level error will not be
            // fixed by another User-Agent; stop retrying to keep failure fast.
            if (not UseProxy) and not (CurlExit in [18, 22, 56]) then
            begin
              StopRetries := True;
              Break;
            end;
            Continue;
          end;

          SetStage(pjsReading, '正在解析订阅内容…');
          if not NormalizePayload(Yaml, Err) then
          begin
            LastErr := Err;
            Continue;
          end;
          if CancelRequested then
          begin
            SetStage(pjsCancelled, '已取消');
            Exit;
          end;

          // The validation command reads FDestFile, so write normalized payload
          // (possibly decoded Base64 / decompressed text) back to it first.
          if not WriteFileText(FDestFile, Yaml) then
          begin
            LastErr := '无法写入临时校验文件。';
            Continue;
          end;

          SetStage(pjsValidating, '正在校验配置（concord -t）…');
          if not RunValidate(OutTxt) then
          begin
            if CancelRequested then
            begin
              SetStage(pjsCancelled, '已取消');
              Exit;
            end;
            Err := CleanCoreOutput(OutTxt);
            if Err = '' then Err := '配置校验失败。';
            if LooksLikeHtml(OutTxt) then
              Err := '服务器返回的是网页（HTML）而不是订阅配置，请检查链接或更换 User-Agent。';
            // Keep a more specific message when available.
            if Pos('网页', Err) > 0 then LastErr := Err else LastErr := '配置校验失败：' + Err;
            Continue;
          end;

          Validated := True;
          Break;
        end;
        if Validated then Break;
      end;

      if not Validated then
      begin
        if CancelRequested then
          SetStage(pjsCancelled, '已取消')
        else
        begin
          if LastErr = '' then LastErr := '订阅下载或校验失败。';
          FailWith(LastErr);
        end;
        Exit;
      end;

      FLock.Enter;
      try
        FYAML := Yaml;
        FStage := pjsFinished;
        FDetail := '下载与校验完成';
      finally
        FLock.Leave;
      end;
    except
      on E: Exception do
      begin
        if CancelRequested then
          SetStage(pjsCancelled, '已取消')
        else
          FailWith('任务异常：' + E.Message);
      end;
    end;
  finally
    SysUtils.DeleteFile(FDestFile);
    SysUtils.DeleteFile(FDestFile + '.unz');
  end;
end;

function TProfileJob.GetState(out AStage: TProfileJobStage; out ADetail, AError: string;
  out ACancelled: Boolean): Boolean;
begin
  FLock.Enter;
  try
    AStage := FStage;
    ADetail := FDetail;
    AError := FError;
    ACancelled := FCancelled or (FStage = pjsCancelled);
    Result := FStage in [pjsFinished, pjsFailed, pjsCancelled];
  finally
    FLock.Leave;
  end;
end;

function TProfileJob.GetYAML: string;
begin
  FLock.Enter;
  try
    Result := FYAML;
  finally
    FLock.Leave;
  end;
end;

function TProfileJob.GetTrafficInfo(out AValid: Boolean; out AUpload, ADownload, ATotal, AExpire: Int64): Boolean;
begin
  FLock.Enter;
  try
    AValid := FTrafficValid;
    AUpload := FTrafficUpload;
    ADownload := FTrafficDownload;
    ATotal := FTrafficTotal;
    AExpire := FTrafficExpire;
    Result := AValid;
  finally
    FLock.Leave;
  end;
end;

end.
