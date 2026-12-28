unit umodel;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, fpjson, jsonparser, uutil;

const
  AUTO_UPDATE_DEFAULT_MINUTES = 720;
  AUTO_UPDATE_MIN_MINUTES = 5;
  AUTO_UPDATE_MAX_MINUTES = 43200; // 30 天

type
  TAppSettings = record
    MixedPort: Integer;
    ControllerPort: Integer;
    Secret: string;
    LogLevel: string;
    Mode: string;          // rule / global / direct
    TestUrl: string;
    SubscriptionUA: string;
    AllowLan: Boolean;
    AutoStartCore: Boolean;
    AutoSystemProxy: Boolean;
    AutoRun: Boolean;
    AutoUpdateSub: Boolean;      // 定时自动更新订阅（默认关闭）
    AutoUpdateMinutes: Integer;  // 自动更新间隔（分钟，默认 720）
    ProxyLanTailscale: Boolean;  // 局域网与 Tailscale 地址也走代理（默认关闭）
    SystemProxy: Boolean;  // desired / current system proxy state
    ActiveProfileId: string;
    PrevProxyValid: Boolean;
    PrevProxyEnable: Integer;
    PrevProxyServer: string;
    PrevProxyOverride: string;
  end;

  TProfile = record
    Id: string;
    Name: string;
    FileName: string;
    Url: string;
    UpdatedAt: string;
    TrafficValid: Boolean;
    TrafficUpload: Int64;
    TrafficDownload: Int64;
    TrafficTotal: Int64;
    TrafficExpire: Int64;
  end;
  TProfileArray = array of TProfile;

  TProxyNode = record
    Name: string;
    Kind: string;
    Delay: Integer;   // -1 = failed/timeout, 0 = unknown, >0 = ms
    Alive: Boolean;
  end;

  TProxyGroup = record
    Name: string;
    Kind: string;
    Now: string;
    Nodes: array of TProxyNode;
  end;
  TProxyGroupArray = array of TProxyGroup;

  TConnInfo = record
    Id: string;
    Host: string;
    Dest: string;
    Network: string;
    ConnType: string;
    Rule: string;
    RulePayload: string;
    Chains: string;
    Process: string;
    Upload: Int64;
    Download: Int64;
  end;

  TConnSnapshot = record
    UpTotal: Int64;
    DownTotal: Int64;
    Memory: Int64;
    Items: array of TConnInfo;
  end;

  TRuleInfo = record
    Index: Integer;
    RuleType: string;
    Payload: string;
    Proxy: string;
    HitCount: Int64;
  end;
  TRuleArray = array of TRuleInfo;

  TLogKind = (lkInfo, lkSuccess, lkWarn, lkError, lkCore);
  TLogLine = record
    Text: string;
    Kind: TLogKind;
    Time: TDateTime;
  end;
  TLogLineArray = array of TLogLine;

  TProfileStore = class
  private
    FDir: string;
    FManifest: string;
    FItems: TProfileArray;
    procedure ScanOrphans;
  public
    constructor Create(const ADataDir: string);
    procedure Reload;
    procedure Save;
    procedure EnsureDefault;
    function Count: Integer;
    function Item(Index: Integer): TProfile;
    function IndexOfId(const Id: string): Integer;
    function Find(const Id: string; out P: TProfile): Boolean;
    function ActiveProfile(const ActiveId: string; out P: TProfile): Boolean;
    function FilePath(const P: TProfile): string;
    function GetYaml(const Id: string; out Yaml: string): Boolean;
    function AddProfile(const AName, AYaml, AUrl: string; out P: TProfile; out Err: string): Boolean;
    function UpdateYaml(const Id, AYaml: string; out Err: string): Boolean;
    function UpdateMeta(const Id, AName, AUrl: string): Boolean;
    function SetTrafficInfo(const Id: string; AValid: Boolean;
      AUpload, ADownload, ATotal, AExpire: Int64): Boolean;
    function DeleteProfile(const Id: string; out Err: string): Boolean;
  end;

function NewSecret: string;
function DefaultSettings: TAppSettings;
function LoadSettings(const Path: string): TAppSettings;
procedure SaveSettings(const Path: string; const S: TAppSettings);
function ValidMode(const M: string): Boolean;
function ModeDisplay(const M: string): string;
function ValidLogLevel(const L: string): Boolean;

function DefaultConfigYaml: string;
procedure AnalyzeYaml(const Yaml: string; out ProxyCount, GroupCount, RuleCount: Integer;
  GroupNames: TStrings = nil);
function BuildRuntimeConfig(const BaseYaml: string; const Settings: TAppSettings): string;

implementation

const
  ModeNames: array[0..2] of string = ('rule', 'global', 'direct');
  LogLevels: array[0..4] of string = ('silent', 'error', 'warning', 'info', 'debug');

function NewSecret: string;
const
  Chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
var
  I: Integer;
begin
  Result := '';
  for I := 1 to 24 do
    Result := Result + Chars[Random(Length(Chars)) + 1];
end;

function DefaultSettings: TAppSettings;
begin
  Result.MixedPort := 7890;
  Result.ControllerPort := 9090;
  Result.Secret := NewSecret;
  Result.LogLevel := 'info';
  Result.Mode := 'rule';
  Result.TestUrl := 'https://www.gstatic.com/generate_204';
  Result.SubscriptionUA := 'clash-verge/v2.4.2';
  Result.AllowLan := False;
  Result.AutoStartCore := True;
  Result.AutoSystemProxy := False;
  Result.AutoRun := False;
  Result.AutoUpdateSub := False;
  Result.AutoUpdateMinutes := AUTO_UPDATE_DEFAULT_MINUTES;
  Result.ProxyLanTailscale := False;
  Result.SystemProxy := False;
  Result.ActiveProfileId := '';
  Result.PrevProxyValid := False;
  Result.PrevProxyEnable := 0;
  Result.PrevProxyServer := '';
  Result.PrevProxyOverride := '';
end;

function ValidMode(const M: string): Boolean;
var
  I: Integer;
begin
  for I := Low(ModeNames) to High(ModeNames) do
    if M = ModeNames[I] then Exit(True);
  Result := False;
end;

function ValidLogLevel(const L: string): Boolean;
var
  I: Integer;
begin
  for I := Low(LogLevels) to High(LogLevels) do
    if L = LogLevels[I] then Exit(True);
  Result := False;
end;

function ModeDisplay(const M: string): string;
begin
  if M = 'global' then Result := '全局模式'
  else if M = 'direct' then Result := '直连模式'
  else Result := '规则模式';
end;

function LoadSettings(const Path: string): TAppSettings;
var
  Txt: string;
  D: TJSONData;
  O: TJSONObject;
  P: Integer;
  M, L: string;
begin
  Result := DefaultSettings;
  if not ReadFileText(Path, Txt) then Exit;
  try
    D := GetJSON(TrimBOM(Txt));
    if not (D is TJSONObject) then
    begin
      D.Free;
      Exit;
    end;
    O := TJSONObject(D);
    try
      P := Integer(JInt(O, 'mixed_port', Result.MixedPort));
      if (P >= 1) and (P <= 65535) then Result.MixedPort := P;
      P := Integer(JInt(O, 'controller_port', Result.ControllerPort));
      if (P >= 1) and (P <= 65535) then Result.ControllerPort := P;

      if O.Find('secret') <> nil then Result.Secret := JStr(O, 'secret', Result.Secret);
      M := JStr(O, 'mode', Result.Mode);
      if ValidMode(M) then Result.Mode := M;
      L := JStr(O, 'log_level', Result.LogLevel);
      if ValidLogLevel(L) then Result.LogLevel := L;
      if O.Find('test_url') <> nil then
      begin
        M := Trim(JStr(O, 'test_url', Result.TestUrl));
        if M <> '' then Result.TestUrl := M;
      end;
      if O.Find('subscription_ua') <> nil then
        Result.SubscriptionUA := Trim(JStr(O, 'subscription_ua', Result.SubscriptionUA));
      Result.AllowLan := JBool(O, 'allow_lan', Result.AllowLan);
      Result.AutoStartCore := JBool(O, 'auto_start_core', Result.AutoStartCore);
      Result.AutoSystemProxy := JBool(O, 'auto_system_proxy', Result.AutoSystemProxy);
      Result.AutoRun := JBool(O, 'auto_run', Result.AutoRun);
      Result.AutoUpdateSub := JBool(O, 'auto_update_sub', Result.AutoUpdateSub);
      P := Integer(JInt(O, 'auto_update_minutes', Result.AutoUpdateMinutes));
      if (P >= AUTO_UPDATE_MIN_MINUTES) and (P <= AUTO_UPDATE_MAX_MINUTES) then
        Result.AutoUpdateMinutes := P;
      Result.ProxyLanTailscale := JBool(O, 'proxy_lan_tailscale', Result.ProxyLanTailscale);
      Result.SystemProxy := JBool(O, 'system_proxy', Result.SystemProxy);
      Result.ActiveProfileId := JStr(O, 'active_profile', Result.ActiveProfileId);
      Result.PrevProxyValid := JBool(O, 'prev_proxy_valid', False);
      Result.PrevProxyEnable := Integer(JInt(O, 'prev_proxy_enable', 0));
      Result.PrevProxyServer := JStr(O, 'prev_proxy_server', '');
      Result.PrevProxyOverride := JStr(O, 'prev_proxy_override', '');
    finally
      O.Free;
    end;
  except
    // Corrupt settings fall back to defaults
  end;
end;

procedure SaveSettings(const Path: string; const S: TAppSettings);
var
  O: TJSONObject;
  Txt: string;
begin
  O := TJSONObject.Create;
  try
    O.Add('mixed_port', S.MixedPort);
    O.Add('controller_port', S.ControllerPort);
    O.Add('secret', S.Secret);
    O.Add('log_level', S.LogLevel);
    O.Add('mode', S.Mode);
    O.Add('test_url', S.TestUrl);
    O.Add('subscription_ua', S.SubscriptionUA);
    O.Add('allow_lan', S.AllowLan);
    O.Add('auto_start_core', S.AutoStartCore);
    O.Add('auto_system_proxy', S.AutoSystemProxy);
    O.Add('auto_run', S.AutoRun);
    O.Add('auto_update_sub', S.AutoUpdateSub);
    O.Add('auto_update_minutes', S.AutoUpdateMinutes);
    O.Add('proxy_lan_tailscale', S.ProxyLanTailscale);
    O.Add('system_proxy', S.SystemProxy);
    O.Add('active_profile', S.ActiveProfileId);
    O.Add('prev_proxy_valid', S.PrevProxyValid);
    O.Add('prev_proxy_enable', S.PrevProxyEnable);
    O.Add('prev_proxy_server', S.PrevProxyServer);
    O.Add('prev_proxy_override', S.PrevProxyOverride);
    Txt := O.FormatJSON([foUseTabChar, foSkipWhiteSpace]);
    WriteFileText(Path, Txt + #10);
  finally
    O.Free;
  end;
end;

{ ---------------- YAML helpers ---------------- }

function SplitLines(const S: string): TStringArray;
var
  I, Start, N: Integer;
  T: string;
begin
  SetLength(Result, 0);
  T := StringReplace(S, #13#10, #10, [rfReplaceAll]);
  T := StringReplace(T, #13, #10, [rfReplaceAll]);
  N := 0;
  Start := 1;
  for I := 1 to Length(T) do
  begin
    if T[I] = #10 then
    begin
      SetLength(Result, N + 1);
      Result[N] := Copy(T, Start, I - Start);
      Inc(N);
      Start := I + 1;
    end;
  end;
  if Start <= Length(T) then
  begin
    SetLength(Result, N + 1);
    Result[N] := Copy(T, Start, Length(T) - Start + 1);
  end;
end;

function JoinLines(const Lines: TStringArray): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Lines) do
  begin
    if I > 0 then Result := Result + #10;
    Result := Result + Lines[I];
  end;
end;

function IndentOf(const L: string): Integer;
var
  I: Integer;
begin
  I := 1;
  while (I <= Length(L)) and (L[I] = ' ') do Inc(I);
  Result := I - 1;
end;

function UnquoteYaml(const S: string): string;
var
  T: string;
begin
  T := Trim(S);
  if Length(T) >= 2 then
  begin
    if (T[1] = '"') and (T[Length(T)] = '"') then
    begin
      T := Copy(T, 2, Length(T) - 2);
      T := StringReplace(T, '\"', '"', [rfReplaceAll]);
      T := StringReplace(T, '\\', '\', [rfReplaceAll]);
      Exit(T);
    end;
    if (T[1] = '''') and (T[Length(T)] = '''') then
    begin
      T := Copy(T, 2, Length(T) - 2);
      T := StringReplace(T, '''''', '''', [rfReplaceAll]);
      Exit(T);
    end;
  end;
  // strip trailing comment for plain scalars
  if (Pos(' #', T) > 0) then
    T := Trim(Copy(T, 1, Pos(' #', T) - 1));
  Result := T;
end;

function ExtractNameFromGroupLine(const L: string): string;
var
  P: Integer;
  Rest: string;
begin
  Result := '';
  Rest := TrimLeft(Copy(L, 2, MaxInt)); // drop leading '-'
  if Copy(Rest, 1, 5) = 'name:' then
  begin
    Result := UnquoteYaml(Copy(Rest, 6, MaxInt));
    Exit;
  end;
  P := Pos('name:', Rest);
  if (P >= 1) and ((P = 1) or (Rest[P - 1] in [' ', '{', ','])) then
    Result := UnquoteYaml(Copy(Rest, P + 5, MaxInt));
end;

procedure AnalyzeYaml(const Yaml: string; out ProxyCount, GroupCount, RuleCount: Integer;
  GroupNames: TStrings);
var
  Lines: TStringArray;
  I, P, Ind: Integer;
  L, Trimmed, Key, Rest, Section: string;
  SectionIndent: Integer;
  GroupPending: Boolean;

  procedure FlushGroupName;
  begin
    GroupPending := False;
  end;

begin
  ProxyCount := 0;
  GroupCount := 0;
  RuleCount := 0;
  if GroupNames <> nil then GroupNames.Clear;
  Lines := SplitLines(TrimBOM(Yaml));
  Section := '';
  SectionIndent := -1;
  GroupPending := False;

  for I := 0 to High(Lines) do
  begin
    L := Lines[I];
    Trimmed := Trim(L);
    if (Trimmed = '') or (Trimmed[1] = '#') then Continue;
    Ind := IndentOf(L);

    if Ind = 0 then
    begin
      Rest := Trimmed;
      if Trimmed[1] = '-' then
      begin
        // top level sequence item: not a section
        Section := '';
        SectionIndent := -1;
        GroupPending := False;
        Continue;
      end;
      P := Pos(':', Rest);
      if P = 0 then
      begin
        Section := '';
        SectionIndent := -1;
        GroupPending := False;
        Continue;
      end;
      Key := LowerCase(Trim(Copy(Rest, 1, P - 1)));
      Section := Key;
      SectionIndent := -1;
      GroupPending := False;
      Continue;
    end;

    if (Section <> 'proxies') and (Section <> 'proxy-groups') and (Section <> 'rules') then
      Continue;

    // a list item belonging to the current section
    if Copy(Trimmed, 1, 2) = '- ' then
    begin
      if SectionIndent < 0 then SectionIndent := Ind;
      if Ind = SectionIndent then
      begin
        if Section = 'proxies' then
          Inc(ProxyCount)
        else if Section = 'rules' then
          Inc(RuleCount)
        else if Section = 'proxy-groups' then
        begin
          Inc(GroupCount);
          if GroupNames <> nil then GroupNames.Add('');
          GroupPending := True;
          Rest := TrimLeft(Copy(Trimmed, 2, MaxInt));
          if StrStartsWith(Rest, 'name:') and (GroupNames <> nil) and (GroupNames.Count > 0) then
          begin
            GroupNames[GroupNames.Count - 1] := UnquoteYaml(Copy(Rest, 6, MaxInt));
            GroupPending := False;
          end;
        end;
      end
      else if (Section = 'proxy-groups') and GroupPending and (Ind > SectionIndent) then
      begin
        // nested list inside the current group, ignore
      end;
      Continue;
    end;

    if Section = 'proxy-groups' then
    begin
      if (GroupPending) and StrStartsWith(Trimmed, 'name:') and (GroupNames <> nil) and (GroupNames.Count > 0) then
      begin
        GroupNames[GroupNames.Count - 1] := UnquoteYaml(Copy(Trimmed, 6, MaxInt));
        GroupPending := False;
      end;
    end;
  end;
end;

function TopLevelKey(const L: string): string;
var
  P: Integer;
begin
  Result := '';
  if (L = '') or (L[1] in [' ', #9, '#', '-']) then Exit;
  P := Pos(':', L);
  if P <= 1 then Exit;
  Result := LowerCase(Trim(Copy(L, 1, P - 1)));
end;

function IsStrippedKey(const Key: string): Boolean;
const
  Keys: array[0..16] of string = (
    'port', 'socks-port', 'mixed-port', 'redir-port', 'tproxy-port',
    'allow-lan', 'bind-address', 'mode', 'log-level',
    'external-controller', 'external-controller-tls', 'external-controller-unix',
    'external-controller-pipe', 'secret', 'profile', 'external-ui', 'external-ui-url'
  );
var
  I: Integer;
begin
  Result := False;
  for I := Low(Keys) to High(Keys) do
    if Key = Keys[I] then Exit(True);
end;

function YSingleQuote(const S: string): string;
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function UnquoteYamlScalar(const S: string): string;
var
  T: string;
begin
  T := Trim(S);
  if (Length(T) >= 2) and (T[1] = '''') and (T[Length(T)] = '''') then
    Result := StringReplace(Copy(T, 2, Length(T) - 2), '''''', '''', [rfReplaceAll])
  else if (Length(T) >= 2) and (T[1] = '"') and (T[Length(T)] = '"') then
    Result := Copy(T, 2, Length(T) - 2)
  else
    Result := T;
end;

{ 开启「代理局域网与 Tailscale」时，在规则列表最前面插入走默认代理策略（MATCH 的策略）
  的网段规则，让 192.168/10/172.16/100.64 的字面 IP 连接不再被订阅自带的直连规则或
  匹配兜底吞掉。只处理 IP-CIDR 且带 no-resolve，不影响域名规则。 }
procedure BuildLanProxyRules(const Kept: TStringArray; Count: Integer;
  out InsertAt: Integer; out InsertLines: TStringArray);
var
  I, J, RulesIdx, RulesEnd: Integer;
  L, T, Raw, MatchPolicy, Indent: string;
  FirstItem, Quoted: Boolean;

  procedure AddRule(const Cidr: string);
  var
    Rule: string;
  begin
    Rule := 'IP-CIDR,' + Cidr + ',' + MatchPolicy + ',no-resolve';
    if Quoted then
      Rule := '''' + StringReplace(Rule, '''', '''''', [rfReplaceAll]) + '''';
    SetLength(InsertLines, Length(InsertLines) + 1);
    InsertLines[High(InsertLines)] := Indent + '- ' + Rule;
  end;

begin
  InsertAt := -1;
  SetLength(InsertLines, 0);
  RulesIdx := -1;
  RulesEnd := Count;
  for I := 0 to Count - 1 do
  begin
    L := Kept[I];
    if (L <> '') and not (L[1] in [' ', #9, '#']) then
    begin
      if RulesIdx >= 0 then
      begin
        RulesEnd := I;
        Break;
      end;
      if TopLevelKey(L) = 'rules' then RulesIdx := I;
    end;
  end;
  if RulesIdx < 0 then Exit;

  MatchPolicy := '';
  Indent := '  ';
  Quoted := False;
  FirstItem := True;
  for I := RulesIdx + 1 to RulesEnd - 1 do
  begin
    L := Kept[I];
    T := Trim(L);
    if (T = '') or (T[1] = '#') or (T[1] <> '-') then Continue;
    Raw := Trim(Copy(T, 2, MaxInt));
    if FirstItem then
    begin
      FirstItem := False;
      J := 0;
      while (J < Length(L)) and (L[J + 1] in [' ', #9]) do Inc(J);
      Indent := Copy(L, 1, J);
      Quoted := (Length(Raw) >= 2) and (Raw[1] = '''') and (Raw[Length(Raw)] = '''');
    end;
    T := UnquoteYamlScalar(Raw);
    if LowerCase(Copy(T, 1, 6)) = 'match,' then
    begin
      T := Trim(Copy(T, 7, MaxInt));
      if T <> '' then MatchPolicy := T;
    end;
  end;
  if MatchPolicy = '' then Exit;

  InsertAt := RulesIdx + 1;
  AddRule('192.168.0.0/16');
  AddRule('10.0.0.0/8');
  AddRule('172.16.0.0/12');
  AddRule('100.64.0.0/10');
end;

function BuildRuntimeConfig(const BaseYaml: string; const Settings: TAppSettings): string;
var
  Lines, Kept, InsertLines: TStringArray;
  I, J, K, Ind, P, InsertAt: Integer;
  L, Key, Mode, Level, Trimmed: string;
  Skipping, InDns: Boolean;
  DnsIndent: Integer;
  Overrides: string;
begin
  Mode := LowerCase(Trim(Settings.Mode));
  if not ValidMode(Mode) then Mode := 'rule';
  Level := LowerCase(Trim(Settings.LogLevel));
  if not ValidLogLevel(Level) then Level := 'info';

  Overrides :=
    '# ===== lazarus-clash runtime overrides =====' + #10 +
    'mixed-port: ' + IntToStr(Settings.MixedPort) + #10 +
    'allow-lan: ' + BoolToStr(Settings.AllowLan, 'true', 'false') + #10 +
    'bind-address: ' + YSingleQuote(BoolToStr(Settings.AllowLan, '*', '127.0.0.1')) + #10 +
    'mode: ' + Mode + #10 +
    'log-level: ' + Level + #10 +
    'external-controller: 127.0.0.1:' + IntToStr(Settings.ControllerPort) + #10 +
    'secret: ' + YSingleQuote(Settings.Secret) + #10 +
    'profile:' + #10 +
    '  store-selected: true' + #10 +
    '  store-fake-ip: true' + #10 +
    '# ===== end of runtime overrides =====' + #10 + #10;

  Lines := SplitLines(TrimBOM(BaseYaml));
  SetLength(Kept, 0);
  K := 0;
  Skipping := False;
  InDns := False;
  DnsIndent := -1;
  for I := 0 to High(Lines) do
  begin
    L := Lines[I];
    if Skipping then
    begin
      if (L = '') or (L[1] in [' ', #9, '#']) then Continue;
      Skipping := False;
    end;
    if (L = '---') or (L = '...') then Continue;
    if (L <> '') and not (L[1] in [' ', #9, '#']) then
    begin
      Key := TopLevelKey(L);
      InDns := Key = 'dns';
      DnsIndent := -1;
      if IsStrippedKey(Key) then
      begin
        Skipping := True;
        InDns := False;
        Continue;
      end;
    end
    else if InDns and (L <> '') and (L[1] <> '#') then
    begin
      // Do not start an inbound DNS listener from the subscription profile:
      // Windows may reserve/exclude the configured port (WSAEACCES 10013) or
      // require administrator privileges for ports such as 53. The proxy core
      // still resolves DNS internally; only the shared DNS listener is removed.
      Ind := 0;
      while (Ind < Length(L)) and (L[Ind + 1] in [' ', #9]) do
        Inc(Ind);
      Trimmed := Trim(L);
      if (Trimmed <> '') and (Trimmed[1] <> '#') then
      begin
        if DnsIndent < 0 then DnsIndent := Ind;
        if Ind = DnsIndent then
        begin
          P := Pos(':', Trimmed);
          if (P > 1) and (LowerCase(Trim(Copy(Trimmed, 1, P - 1))) = 'listen') then
            Continue;
        end;
      end;
    end;
    SetLength(Kept, K + 1);
    Kept[K] := L;
    Inc(K);
  end;

  // 局域网 / Tailscale 地址也走代理：在 rules 最前面插入网段规则
  if Settings.ProxyLanTailscale then
    BuildLanProxyRules(Kept, K, InsertAt, InsertLines)
  else
  begin
    InsertAt := -1;
    SetLength(InsertLines, 0);
  end;

  // drop leading empty lines of the original body
  I := 0;
  while (I < K) and (Trim(Kept[I]) = '') do Inc(I);
  while (I < K) do
  begin
    if (InsertAt = I) and (Length(InsertLines) > 0) then
      for J := 0 to High(InsertLines) do
        Overrides := Overrides + InsertLines[J] + #10;
    Overrides := Overrides + Kept[I] + #10;
    Inc(I);
  end;
  Result := Overrides;
end;

function DefaultConfigYaml: string;
begin
  Result :=
    '# lazarus-clash 默认配置' + #10 +
    '# 可直接在此添加 proxies / proxy-groups，或从订阅 URL 导入配置。' + #10 +
    'mixed-port: 7890' + #10 +
    'allow-lan: false' + #10 +
    'mode: rule' + #10 +
    'log-level: info' + #10 +
    'ipv6: false' + #10 +
    'external-controller: 127.0.0.1:9090' + #10 +
    'secret: ""' + #10 +
    'unified-delay: true' + #10 +
    'tcp-concurrent: true' + #10 +
    'profile:' + #10 +
    '  store-selected: true' + #10 +
    '  store-fake-ip: true' + #10 +
    'proxy-groups:' + #10 +
    '  - name: "🚀 节点选择"' + #10 +
    '    type: select' + #10 +
    '    proxies:' + #10 +
    '      - DIRECT' + #10 +
    '  - name: "🛑 广告拦截"' + #10 +
    '    type: select' + #10 +
    '    proxies:' + #10 +
    '      - REJECT' + #10 +
    '      - DIRECT' + #10 +
    'rules:' + #10 +
    '  - DOMAIN-SUFFIX,local,DIRECT' + #10 +
    '  - IP-CIDR,127.0.0.0/8,DIRECT,no-resolve' + #10 +
    '  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve' + #10 +
    '  - IP-CIDR,172.16.0.0/12,DIRECT,no-resolve' + #10 +
    '  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve' + #10 +
    '  - DOMAIN-SUFFIX,ads.example.com,🛑 广告拦截' + #10 +
    '  - MATCH,🚀 节点选择' + #10;
end;

{ ---------------- TProfileStore ---------------- }

constructor TProfileStore.Create(const ADataDir: string);
begin
  inherited Create;
  FDir := IncludeTrailingPathDelimiter(ADataDir) + 'profiles';
  FManifest := IncludeTrailingPathDelimiter(ADataDir) + 'profiles.json';
  ForceDirectories(FDir);
  SetLength(FItems, 0);
end;

procedure TProfileStore.Save;
var
  Arr: TJSONArray;
  O: TJSONObject;
  I: Integer;
  Txt: string;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(FItems) do
    begin
      O := TJSONObject.Create;
      O.Add('id', FItems[I].Id);
      O.Add('name', FItems[I].Name);
      O.Add('file', FItems[I].FileName);
      O.Add('url', FItems[I].Url);
      O.Add('updated', FItems[I].UpdatedAt);
      if FItems[I].TrafficValid then
      begin
        O.Add('sub_upload', FItems[I].TrafficUpload);
        O.Add('sub_download', FItems[I].TrafficDownload);
        O.Add('sub_total', FItems[I].TrafficTotal);
        O.Add('sub_expire', FItems[I].TrafficExpire);
      end;
      Arr.Add(O);
    end;
    Txt := Arr.FormatJSON([foUseTabChar, foSkipWhiteSpace]);
    WriteFileText(FManifest, Txt + #10);
  finally
    Arr.Free;
  end;
end;

procedure TProfileStore.ScanOrphans;
var
  SR: TSearchRec;
  P: TProfile;
  Base: string;
  I: Integer;
  Exists: Boolean;
  Added: Boolean;
begin
  Added := False;
  if FindFirst(IncludeTrailingPathDelimiter(FDir) + '*.yaml', faAnyFile, SR) <> 0 then Exit;
  try
    repeat
      if (SR.Attr and faDirectory) <> 0 then Continue;
      Exists := False;
      for I := 0 to High(FItems) do
        if (FItems[I].FileName = SR.Name) or (FItems[I].Id = ChangeFileExt(SR.Name, '')) then
        begin
          Exists := True;
          Break;
        end;
      if Exists then Continue;
      FillChar(P, SizeOf(P), 0);
      Base := ChangeFileExt(SR.Name, '');
      P.Id := Base;
      P.FileName := SR.Name;
      P.Url := '';
      P.Name := Base;
      P.UpdatedAt := FormatDateTime('yyyy-mm-dd hh:nn', SR.TimeStamp);
      SetLength(FItems, Length(FItems) + 1);
      FItems[High(FItems)] := P;
      Added := True;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  if Added then Save;
end;

procedure TProfileStore.Reload;
var
  Txt: string;
  D: TJSONData;
  Arr: TJSONArray;
  O: TJSONObject;
  I: Integer;
  P: TProfile;
begin
  SetLength(FItems, 0);
  if not ReadFileText(FManifest, Txt) then
  begin
    ScanOrphans;
    Exit;
  end;
  try
    D := GetJSON(TrimBOM(Txt));
    try
      if D is TJSONArray then
      begin
        Arr := TJSONArray(D);
        for I := 0 to Arr.Count - 1 do
        begin
          if not (Arr.Items[I] is TJSONObject) then Continue;
          O := TJSONObject(Arr.Items[I]);
          P.Id := JStr(O, 'id');
          P.Name := JStr(O, 'name');
          P.FileName := JStr(O, 'file');
          P.Url := JStr(O, 'url');
          P.UpdatedAt := JStr(O, 'updated');
          P.TrafficValid := (O.Find('sub_upload') <> nil) or (O.Find('sub_download') <> nil) or
            (O.Find('sub_total') <> nil) or (O.Find('sub_expire') <> nil);
          P.TrafficUpload := 0;
          P.TrafficDownload := 0;
          P.TrafficTotal := 0;
          P.TrafficExpire := 0;
          if P.TrafficValid then
          begin
            P.TrafficUpload := JInt(O, 'sub_upload', 0);
            P.TrafficDownload := JInt(O, 'sub_download', 0);
            P.TrafficTotal := JInt(O, 'sub_total', 0);
            P.TrafficExpire := JInt(O, 'sub_expire', 0);
          end;
          if (P.Id = '') or (P.FileName = '') then Continue;
          if P.Name = '' then P.Name := P.Id;
          if IndexOfId(P.Id) >= 0 then Continue;
          if FileExists(FilePath(P)) then
          begin
            SetLength(FItems, Length(FItems) + 1);
            FItems[High(FItems)] := P;
          end;
        end;
      end;
    finally
      D.Free;
    end;
  except
    SetLength(FItems, 0);
  end;
  ScanOrphans;
end;

procedure TProfileStore.EnsureDefault;
var
  P: TProfile;
  Err: string;
begin
  if Length(FItems) > 0 then Exit;
  AddProfile('默认配置', DefaultConfigYaml, '', P, Err);
end;

function TProfileStore.Count: Integer;
begin
  Result := Length(FItems);
end;

function TProfileStore.Item(Index: Integer): TProfile;
begin
  Result := FItems[Index];
end;

function TProfileStore.IndexOfId(const Id: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FItems) do
    if FItems[I].Id = Id then Exit(I);
  Result := -1;
end;

function TProfileStore.Find(const Id: string; out P: TProfile): Boolean;
var
  I: Integer;
begin
  I := IndexOfId(Id);
  Result := I >= 0;
  if Result then P := FItems[I] else FillChar(P, SizeOf(P), 0);
end;

function TProfileStore.ActiveProfile(const ActiveId: string; out P: TProfile): Boolean;
begin
  Result := Find(ActiveId, P);
  if not Result and (Length(FItems) > 0) then
  begin
    P := FItems[0];
    Result := True;
  end;
  if not Result then FillChar(P, SizeOf(P), 0);
end;

function TProfileStore.FilePath(const P: TProfile): string;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + P.FileName;
end;

function TProfileStore.GetYaml(const Id: string; out Yaml: string): Boolean;
var
  P: TProfile;
begin
  Result := False;
  Yaml := '';
  if not Find(Id, P) then Exit;
  Result := ReadFileText(FilePath(P), Yaml);
end;

function TProfileStore.AddProfile(const AName, AYaml, AUrl: string; out P: TProfile;
  out Err: string): Boolean;
var
  Id, Name, FPath: string;
  I: Integer;
begin
  Result := False;
  Err := '';
  FillChar(P, SizeOf(P), 0);
  Name := Trim(AName);
  if Name = '' then Name := '未命名配置';
  if Trim(AYaml) = '' then
  begin
    Err := '配置内容为空。';
    Exit;
  end;

  Id := '';
  for I := 1 to 20 do
  begin
    Id := 'p' + FormatDateTime('yyyymmddhhnnsszzz', Now) + IntToHex(Random(65535), 4);
    if IndexOfId(Id) < 0 then
    begin
      FPath := IncludeTrailingPathDelimiter(FDir) + Id + '.yaml';
      if not FileExists(FPath) then Break;
    end;
    Id := '';
  end;
  if Id = '' then
  begin
    Err := '无法生成配置标识。';
    Exit;
  end;

  FPath := IncludeTrailingPathDelimiter(FDir) + Id + '.yaml';
  if not WriteFileText(FPath, AYaml) then
  begin
    Err := '无法写入配置文件：' + FPath;
    Exit;
  end;

  P.Id := Id;
  P.Name := Name;
  P.FileName := Id + '.yaml';
  P.Url := Trim(AUrl);
  P.UpdatedAt := FormatDateTime('yyyy-mm-dd hh:nn', Now);
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := P;
  Save;
  Result := True;
end;

function TProfileStore.UpdateYaml(const Id, AYaml: string; out Err: string): Boolean;
var
  I: Integer;
  FPath: string;
begin
  Result := False;
  Err := '';
  I := IndexOfId(Id);
  if I < 0 then
  begin
    Err := '找不到该配置。';
    Exit;
  end;
  FPath := FilePath(FItems[I]);
  if not WriteFileText(FPath, AYaml) then
  begin
    Err := '无法写入配置文件。';
    Exit;
  end;
  FItems[I].UpdatedAt := FormatDateTime('yyyy-mm-dd hh:nn', Now);
  Save;
  Result := True;
end;

function TProfileStore.UpdateMeta(const Id, AName, AUrl: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  I := IndexOfId(Id);
  if I < 0 then Exit;
  if Trim(AName) <> '' then FItems[I].Name := Trim(AName);
  FItems[I].Url := Trim(AUrl);
  Save;
  Result := True;
end;

function TProfileStore.SetTrafficInfo(const Id: string; AValid: Boolean;
  AUpload, ADownload, ATotal, AExpire: Int64): Boolean;
var
  I: Integer;
begin
  Result := False;
  I := IndexOfId(Id);
  if I < 0 then Exit;
  FItems[I].TrafficValid := AValid;
  if AValid then
  begin
    if AUpload < 0 then AUpload := 0;
    if ADownload < 0 then ADownload := 0;
    if ATotal < 0 then ATotal := 0;
    if AExpire < 0 then AExpire := 0;
    FItems[I].TrafficUpload := AUpload;
    FItems[I].TrafficDownload := ADownload;
    FItems[I].TrafficTotal := ATotal;
    FItems[I].TrafficExpire := AExpire;
  end
  else
  begin
    FItems[I].TrafficUpload := 0;
    FItems[I].TrafficDownload := 0;
    FItems[I].TrafficTotal := 0;
    FItems[I].TrafficExpire := 0;
  end;
  Save;
  Result := True;
end;

function TProfileStore.DeleteProfile(const Id: string; out Err: string): Boolean;
var
  I, J: Integer;
  FPath: string;
begin
  Result := False;
  Err := '';
  I := IndexOfId(Id);
  if I < 0 then
  begin
    Err := '找不到该配置。';
    Exit;
  end;
  FPath := FilePath(FItems[I]);
  try
    if FileExists(FPath) then DeleteFile(FPath);
  except
    Err := '无法删除配置文件。';
    Exit;
  end;
  if I < High(FItems) then
    for J := I to High(FItems) - 1 do
      FItems[J] := FItems[J + 1];
  SetLength(FItems, Length(FItems) - 1);
  Save;
  Result := True;
end;

initialization
  Randomize;
end.
