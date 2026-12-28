# lazarus-clash

**English** | [简体中文](README.zh-CN.md)

A Clash-compatible desktop proxy client for Windows built with **Lazarus / Free Pascal (LCL Win32)**, bundling the **Concord v0.1.1.3** core (from `concord-v0.1.1.3-x86_64-pc-windows-msvc.zip`).

The UI uses a dark theme rendered with anti-aliased GDI+ drawing. Every feature is implemented in native Pascal code — no WebView, Electron, or additional runtime required.

---

## Features

- **Core management**: auto-discovers / extracts the Concord core (`core\concord.exe` and `core\concord_tsnet.dll`), starts, stops and restarts it, auto-starts it with the app, captures core output in real time, and detects unexpected exits.
- **Startup protection**: the core is launched as `concord run -c data\runtime\config.yaml -d data\work`; if Concord fails to apply the config and silently falls back to its built-in default profile, the client detects this from the logs, aborts startup, and cleans up the process.
- **Dashboard**: core status, Rule / Global / Direct mode switch, upload / download rates, 60-second live traffic chart, active connection count, core process Working Set memory, and uptime.
- **Proxy**: proxy group cards and a node grid, manual node selection, per-node / per-group / test-all latency tests, latency badges (green / yellow / red / timeout), group order taken from the config, and the `GLOBAL` group in global mode. Node selection is persisted by Concord in `selected.bin`.
- **Subscriptions / profiles**:
  - Create a profile from a template, import a local YAML file, or download a subscription by URL;
  - **Async download & validation**: URL import and updates run on a background thread with a non-modal task card in the bottom-right corner (stage, elapsed time, progress animation, Cancel button). You can keep using other pages while it runs; cancelling terminates the `curl` / `concord -t` child process;
  - **FlClash-compatible download strategy**: when the core is running, downloads first go through the local mixed proxy (loopback hosts go direct); the User-Agent is configurable and retried in order `clash-verge` → `ClashforWindows` → desktop browser UA on failure; handles gzip / zlib compression (including responses without a declared `Content-Encoding`), Base64-wrapped Clash YAML, and HTML login / error pages;
  - **Bundled geodata**: `core\geo` ships `geoip.metadb`, `geosite.dat`, `geoip.dat`, and `ASN.mmdb`, copied to `data\work` on startup so subscriptions using `GEOIP` / `GEOSITE` rules can be validated and started offline;
  - **Subscription traffic info**: on import and update, the `Subscription-Userinfo` response headers (upload / download / total / expiry) are saved and shown on profile cards (used, remaining, expiry date, with color warnings when expired or nearly exhausted);
  - Edit YAML (`Ctrl+Enter` to save; written only after `concord -t -c` validation passes);
  - Enable / switch profiles (the core restarts automatically while running), update remote subscriptions, delete profiles;
  - **Auto refresh & latency testing**: after the core starts successfully, the active remote subscription is refreshed once (downloaded and validated in the background, then the core restarts with the new config). Every successful refresh of the active subscription (manual update, startup refresh, or scheduled auto-update) triggers a full-node latency test in the background;
  - **Scheduled auto-update**: the top of the Subscriptions page has an "Auto-update subscriptions" switch (**off by default**) and an interval field (**default 720 minutes**, range 5–43200, digits only). The field is editable only while the switch is off; once enabled it becomes read-only and shows the active interval (turn the switch off to change it). When enabled, every profile with a subscription URL is refreshed sequentially at that interval (active profile first). Auto-updates share the same background task card as manual jobs and run one at a time; if a job is already running when the interval fires, the update waits until it finishes. Clicking Cancel on the task card aborts the current job and clears the pending queue. Changes are saved immediately to `data\settings.json` (`auto_update_sub` / `auto_update_minutes`);
  - Shows proxy / group / rule counts, last-updated time, and source.
- **System proxy**: one-click toggle for the Windows system proxy. The previous registry proxy settings are backed up before enabling and restored when the core stops, the app exits, or a crash recovery is detected — without disturbing other proxy clients' settings.
- **System tray**: persistent tray icon with a context menu (`Show`, `Rule`, `Global`, `Direct`, `System Proxy`, `Exit`); single or double click restores the main window; closing the main window hides it to the tray and keeps running.
- **Connections**: live list of active connections showing host, destination, network, rule, chain (in chain order with emoji stripped), and upload / download bytes; close single connections or all of them.
- **Rules**: rule list with localized type labels, payload, policy, and hit counts; keyword search and mouse-wheel paging.
- **Logs**: live core stdout / stderr and client events, classifying Concord `[INFO]` / `[WARNING]` / `[ERROR]` lines; pause scrolling and clear, keeping up to 2500 lines.
- **Settings**: mixed port, controller port, controller API token (port 9090, shown in plain text with one-click copy), allow LAN, proxy LAN / Tailscale addresses (off by default), log level, latency test URL, subscription download User-Agent, auto-start core, run at login, auto-enable system proxy; one-click access to the data / profiles / core folders.
- **Details**: high-DPI aware (scales with the system DPI, crisp text), single-instance guard, modal dialogs and Toast notifications, validation with clear messages (Chinese UI), emoji in proxy / rule names cleaned to readable plain text.

---

## Quick start

1. Run `lazarus-clash.exe` (Windows 10 / 11 x64).
2. On first launch, a `data\` directory is created next to the executable with a default profile, and the Concord core starts automatically (default mixed proxy port `127.0.0.1:7890`, controller API `127.0.0.1:9090`).
3. Click the **System Proxy** switch in the top-right corner to take over the Windows system proxy, then import your own YAML config or subscription URL on the **Subscriptions** page.
4. Closing the window hides the app to the system tray and keeps it running. Choose **Exit** from the tray menu to disable the system proxy, restore your original Windows proxy settings, and stop the core.

> Administrator privileges are not required for system proxy mode. The binary is not code-signed; if SmartScreen warns on first run, choose "Run anyway".

### Runtime directory layout

```text
lazarus-clash.exe                       Main executable
core\concord.exe                        Concord core
core\concord_tsnet.dll                  Concord runtime library (must sit beside concord.exe)
core\dist.json                          Concord release info (version)
core\LICENSE / THIRD_PARTY_NOTICES.md   Concord license files
core\geo\                               Bundled geodata (geoip.metadb / geosite.dat / geoip.dat / ASN.mmdb)
concord-v0.1.1.3-x86_64-pc-windows-msvc.zip  Original core release zip (auto-extract source)
README.md / README.zh-CN.md             Documentation
build.ps1                               Build script
data\                                   Created at runtime
  settings.json                         Client settings
  profiles.json                         Profile manifest
  profiles\<id>.yaml                    Individual profile files
  runtime\config.yaml                   Runtime config source after injecting settings (passed to concord -c)
  work\                                 Concord working directory (config copy, selected.bin, geodata, cache, ...)
    config.yaml                         Config copied and owned by Concord on startup
  temp\                                 Download / validation temp files
src\                                    All Pascal sources and the Lazarus project
  lazarus-clash.lpi / lazarus-clash.lpr Project files
  appicon.res                           App icon resource (merged into the exe for window and tray)
  appicon.ico                           App icon source
  umain.pas                             Main form, application flow
  ucore.pas                             Core process management, REST API, system proxy, delay test pool, geodata copy
  uprofilejob.pas                       Subscription download / validation worker thread (UA retry, proxy, decompression, cancel)
  umodel.pas                            Settings / profile store, YAML inspection, runtime config generation
  u*dview.pas / ushell.pas etc.         Pages and UI shell
  ucontrols.pas / udialogs.pas          Flat buttons, switches, Toast, modal dialogs
  ugfx.pas                              Flat GDI+ API wrapper (rounded rects, gradients, circles, lines ...)
  uutil.pas / ubaseview.pas             Utilities, theme palette, base view, hit regions
```

If `core\concord.exe` is missing, the app looks for a `concord-*.zip` next to itself and extracts it into `core\` with the system `tar.exe` (or PowerShell `Expand-Archive`). `concord.exe` must be in the same folder as `concord_tsnet.dll`.

### Build output directory

Everything produced by `build.ps1` goes into `build\`:

```text
build\
  lazarus-clash.exe                       Main executable
  README.md / README.zh-CN.md             Documentation
  core\                                   Concord core and geodata required at runtime
  lazarus-clash-v1.0.2-win64.zip          Release archive
  lib\win64-x86_64\                       FPC intermediate units / objects
```

`build\` itself is directly runnable (first run creates `build\data`); the release archive contains the same files under a top-level `lazarus-clash-v1.0.2-win64\` folder.

---

## Pages

| Page | Description |
| --- | --- |
| Dashboard | Core status, mode switch, rate / connection / memory cards, 60-second traffic chart, current profile overview |
| Proxy | Click a node card to select it (`Selector` groups) or test it (non-manual groups); click a latency badge to test that node; "Test all" in the top-right corner |
| Subscriptions | New profile, import file, import from URL (optional name and immediate activation), edit, update, enable, delete; async jobs shown on the bottom-right task card and cancellable; below the toolbar there is an "Auto-update subscriptions" switch (off by default) and an interval field in minutes (default 720, digits only, applied on Enter / focus loss / switching the toggle; read-only while enabled, range 5–43200); after the core starts, the active remote subscription refreshes automatically and then all nodes are latency-tested |
| Connections | Live active connections; close single or all |
| Rules | Rule list, type and policy, hit counts, keyword search |
| Logs | Core stdout / stderr and client events; pause scrolling / clear |
| Settings | Ports, controller API token (port 9090, one-click copy), LAN access, proxy LAN / Tailscale addresses toggle, log level, startup options, latency test URL, subscription UA, folder shortcuts |

### Modes

- **Rule mode**: route traffic using the `rules` in the active profile (default).
- **Global mode**: all traffic goes through the node currently selected in the `GLOBAL` group. After switching to global mode, pick the node in the `GLOBAL` group on the Proxy page (defaults to `DIRECT`).
- **Direct mode**: everything goes direct.

### Latency testing

- The default test URL is `https://www.gstatic.com/generate_204`; it can be changed in Settings.
- Latency tests use Concord's Clash-compatible REST API `/proxies/{name}/delay?timeout=...&url=...`, with at most 4 concurrent worker threads and a 5-second timeout per node.
- `REJECT` / rejected nodes report "timeout", which is expected.
- Results are kept in memory and merged with the historical latency reported by Concord. The in-memory cache is cleared when the core restarts, but auto-test groups still show the history recorded by the core.
- After every successful refresh of the active subscription (manual update or startup auto-refresh), a full-node latency test is started in the background; if a previous test run is still active, the new one starts after it finishes.

---

## Integration with the Concord core

lazarus-clash uses the Clash-compatible controller API exposed by Concord:

- `GET /version`, `GET /proxies`, `GET /rules`, `GET /connections`, `GET /configs`
- `GET /proxies/{name}/delay?timeout=<ms>&url=<url>`
- `PUT /proxies/{group}` (select node), `PATCH /configs` (switch `mode`)
- `DELETE /connections/{id}`, `DELETE /connections` (close connections)
- The controller token is verified via `Authorization: Bearer <secret>`
- That token is the **Controller API Token (9090)** on the Settings page: the field shows the current token in plain text, and the **Copy** button copies the field contents to the clipboard. It copies the current input value — edits are only written to `settings.json`, and take effect in the core, after clicking **Save & Apply**.

Notes:

- The `memory` field of `/connections` is not the real process RSS; the dashboard reads the `concord.exe` Working Set via Win32 `GetProcessMemoryInfo` instead.
- Config validation uses `concord -t -c <file>`; on failure `{"error":"..."}` is parsed, on success `{"warnings":[...]}` is accepted.
- Core logs are text lines prefixed with `[INFO]` / `[WARNING]` / `[ERROR]`; the client colors them by prefix.
- When Concord cannot apply a config it may fall back to its built-in default profile and keep running; the client detects `config apply failed` / `built-in default` markers during startup and treats it as a startup failure.
- Node selection is persisted in `data\work\selected.bin`.

---

## Subscription download & validation (FlClash-compatible)

URL import and updates are performed by a background thread in `src\uprofilejob.pas`; the main thread only polls its state with an 80 ms timer and updates the task card in the bottom-right corner.

1. **Network path**
   - If the core is running and the target host is not a loopback address, the first attempt downloads through the local mixed proxy `http://127.0.0.1:<mixed-port>` (same as FlClash, so subscription hosts unreachable directly still work);
   - If the proxy attempt fails, it automatically retries directly, passing `--noproxy *` so stray `http_proxy` / `https_proxy` environment variables do not interfere.
2. **User-Agent**
   - Prefers **Settings → Subscription download User-Agent** (default `clash-verge/v2.4.2`);
   - If the download is rejected or the content fails validation, it retries with `ClashforWindows/0.19.23` and then a desktop browser UA;
   - Network-level errors such as DNS or connection timeouts do not cycle through UAs, to avoid long waits.
3. **Response handling**
   - `curl --compressed` handles responses with `Content-Encoding: gzip/deflate`;
   - Responses with no declared encoding but gzip (`1F 8B`) or zlib (`78 xx`) bodies are decompressed via system PowerShell / .NET;
   - UTF-8 BOM is stripped; HTML login / error pages are detected and rejected with a clear reason;
   - If the body is not YAML but Base64, it is decoded first; if the result is Clash YAML it is validated and saved, if it is a node share link (`vmess://` etc.) the user is told to use a Clash-format subscription.
4. **Validation**
   - Validated with `concord -t -c <temp file>`; on failure the next UA / transport is tried; if all fail, an error dialog shows the reason and the full output goes to the Logs page.
   - Geodata from `core\geo` is copied to `data\work` during core initialization, so real subscriptions with `GEOIP` / `GEOSITE` rules validate and start offline.
5. **Cancel & exit**
   - **Cancel** on the task card sets the cancel flag and terminates the running `curl` or `concord -t` child process; the main thread then removes temp files and reports "Subscription task cancelled";
   - On exit, the app cancels and waits for any background job before stopping the core.
6. **Restrictions while a job runs**
   - Only one subscription job runs at a time; during a job, importing, updating, editing, deleting, creating profiles, and saving settings are temporarily blocked with a Toast, while Dashboard, Proxy, Connections, Rules, and Logs remain fully usable.

---

## Runtime config generation

Every time the core starts, the app merges the active profile YAML with client settings, writes `data\runtime\config.yaml`, and launches Concord as `concord run -c data\runtime\config.yaml -d data\work`. Concord copies it to `data\work\config.yaml` and owns it from then on.

The following top-level keys are stripped from the original YAML and overridden by settings:

`port`, `socks-port`, `mixed-port`, `redir-port`, `tproxy-port`, `allow-lan`, `bind-address`, `mode`, `log-level`, `external-controller`, `external-controller-tls`, `external-controller-unix`, `external-controller-pipe`, `secret`, `profile`, `external-ui`, `external-ui-url`

Everything else (`proxies`, `proxy-providers`, `proxy-groups`, `rules`, `dns`, `tun`, `sniffer`, etc.) is kept as-is, so:

- Ports, controller, mode, and secret from a subscription are ignored — the Settings page is authoritative;
- Advanced config (proxies, policy groups, rules, DNS, TUN, ...) is maintained directly in the YAML editor;
- `profile.store-selected` and `profile.store-fake-ip` are forced to `true`;
- **Proxy LAN / Tailscale addresses** (Settings → `proxy_lan_tailscale`, off by default): when enabled, four `IP-CIDR` rules are inserted at the very top of `rules:` — `192.168.0.0/16`, `10.0.0.0/8`, `172.16.0.0/12`, and `100.64.0.0/10` (Tailscale / CGNAT) — each with `no-resolve`, targeting the policy used by the profile's `MATCH` rule. Literal-IP connections to those ranges then follow the default proxy policy instead of the subscription's `DIRECT` rules; domain-based rules and DNS behavior are unchanged. The setting takes effect after the core restarts (the app restarts it automatically when you save settings while the core is running); if the profile has no `MATCH` rule, no rules are injected;
- `dns.listen` is removed from the runtime config so a DNS listener port specified by a subscription cannot break core startup on Windows (reserved / excluded ports causing `WSAEACCES 10013`, or privileged ports like 53). Internal DNS resolution by the core is unaffected;
- If a subscription relies on YAML anchors inside stripped keys, the config needs manual adjustment.

> TUN mode: there is no one-click TUN switch, but the `tun` section of subscriptions is not removed. If you really need TUN, provide `wintun.dll` yourself and run the core as administrator; you accept the associated risks.

---

## System proxy implementation & protection

- Written to: `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`
  - Enable: `ProxyEnable = 1`, `ProxyServer = 127.0.0.1:<mixed port>`, `ProxyOverride = <local>`
  - Changes are broadcast with `InternetSetOptionW`.
- Before enabling, the original `ProxyEnable / ProxyServer / ProxyOverride` values are backed up to `data\settings.json` (`prev_proxy_*`).
- The backup is restored and the fields cleared when the system proxy is turned off, the core stops, switching profiles fails to restart, or the app exits.
- If the app crashes (e.g. killed from Task Manager) with auto-start core disabled, the next launch checks whether the registry still points at this app's mixed port and turns the system proxy off to avoid losing connectivity.

---

## Building from source

Requirements: Windows x64, Lazarus 4.8 (FPC 3.2.2, Win32/Win64 widgetset).

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

Or manually:

```powershell
C:\lazarus\lazbuild.exe .\src\lazarus-clash.lpi
```

- The build target is `build\lazarus-clash.exe`;
- `build.ps1` copies `README.md`, `README.zh-CN.md`, and `core\` into `build\` and produces `build\lazarus-clash-v1.0.2-win64.zip`;
- After compilation, FPC's `strip.exe --strip-all` is run; the stripped binary is ~3 MB (an unstripped debug build is ~29 MB);
- Intermediate units go to `build\lib\win64-x86_64\`;
- The icon resource `src\appicon.res` is generated from `src\appicon.ico` (regenerate with `lazres src\appicon.res src\appicon.ico=APPICON` if you change the icon); the resource name is `APPICON` so LCL does not try to read PNG-compressed icon frames directly at startup; `src\lazarus-clash.res` is the project manifest resource generated by Lazarus;
- Close any running `lazarus-clash.exe` before building, otherwise the linker cannot overwrite the executable.

You can also open `src\lazarus-clash.lpi` directly in the Lazarus IDE. The entire UI is created in code; there are no `.lfm` form files.

---

## Known limitations

- Windows x64 only (depends on Win32 APIs, GDI+, WinINet registry system proxy, and the system `curl.exe` / `tar.exe`; Windows 10 1803+ ships both curl and tar).
- Feature coverage is bounded by what the Concord core supports; features specific to Mihomo that Concord lacks will not work, and unsupported proxy types may be flagged with a warning and quarantined by Concord.
- `concord -t` may exit with code 0 and `warnings` when it can only quarantine some nodes; such configs are treated as usable.
- No one-click TUN switch or service mode (see above).
- Closing the main window hides the app to the tray; use **Exit** from the tray menu to fully quit — that is when the core stops and the system proxy is cleaned up.
- No auto-hide-to-tray or silent startup on login.
- Profiles cannot be renamed (edit the YAML content in the editor instead; names come from the file name or the URL import dialog).
- Remote subscriptions refresh the active one once after core startup and can be updated manually; scheduled auto-update is off by default and must be enabled on the Subscriptions page with an interval (default 720 minutes, min 5, max 43200). Only profiles with a subscription URL can be auto-updated (locally imported or newly created profiles have no URL).
- Base64 node share links (`vmess://`, `vless://`, `ss://`, ...) cannot be converted to Clash YAML; if your provider only returns those, use a Clash-format subscription or import through a client that converts links, such as FlClash.
- The Connections and Rules pages are read-only; connections cannot be filtered or sorted by process / host.
- The Logs page has no search or level filter, only pause / clear; very long lines are truncated horizontally.
- Emoji in node names / rule policies are stripped to plain text in the UI (the underlying config and API calls still use the original names).
- Concord requires `concord_tsnet.dll` next to `concord.exe`. If `data\work` lacks geodata and the config uses `GEOIP` / `GEOSITE`, the core may fail to apply the config; the client then reports a startup failure and logs the reason.
- The binary is unsigned; some security software may flag it. Rebuild it yourself with Lazarus if you prefer.

---

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Core fails to start | Check the last lines of the Logs page. Common causes: port already in use, YAML syntax error, missing geodata, missing `concord_tsnet.dll`, or config application failure |
| "Failed to load core config" message | Concord fell back to its built-in default profile (all connections will be rejected). Inspect `[ERROR]` lines on the Logs page and fix the config |
| Import / edit rejected | The app validates first with `concord -t -c <temp file>`; the dialog shows Concord's error message |
| System proxy toggle grayed out or asks to start the core | By design: the system proxy cannot be enabled while the core is stopped. Start the core first |
| No internet after enabling the system proxy | Make sure the core is running, the mixed port is not occupied by another program, and the Windows proxy settings have not been overwritten by security software. Turning the system proxy off restores the original settings |
| All nodes time out in latency tests | Check that the test URL is reachable, the subscription nodes are valid, and local network / firewall settings. `REJECT` nodes timing out is expected |
| No core output on the Logs page | Make sure the core actually started; stdout / stderr are piped in real time, and validation failures or early exits are shown as well |
| "Core not found" at startup | Make sure `core\concord.exe` and `core\concord_tsnet.dll` exist, or place a `concord-*.zip` in the app root directory so the app extracts it automatically |

---

## Third-party components

- **Concord** v0.1.1.3 (`concord-v0.1.1.3-x86_64-pc-windows-msvc.zip`) — core binary and runtime library extracted from the release zip provided with this project; see `core\LICENSE` and `core\THIRD_PARTY_NOTICES.md` for licenses and notices.
- **Lazarus / Free Pascal / LCL** — compiler and widget library, under their respective open-source licenses.
- **GeoIP / GeoSite data** (`core\geo`) — GeoIP / GeoSite / ASN databases from the MetaCubeX rule datasets, under their original open-source licenses; used for `GEOIP` / `GEOSITE` routing and offline validation.
- UI rendering and all application logic are original code of this project.
