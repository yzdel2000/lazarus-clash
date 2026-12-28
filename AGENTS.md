# AGENTS.md

## Project

Windows-only (x64) Clash-compatible desktop client built with Lazarus / Free Pascal (LCL Win32), GDI+ custom drawing, and the bundled Concord core (`core/`). The UI is created entirely in code (no `.lfm` files); user-facing text is Simplified Chinese. `README.md` (English) and `README.zh-CN.md` (Simplified Chinese) are the detailed feature/behavior spec — keep both in sync when changing user-visible behavior.

## Build and verification

- No automated tests, linter, or formatter. Verification is compiling plus manual testing / validating YAML with `concord -t -c <file>`.
- Standard build (from repo root): `powershell -ExecutionPolicy Bypass -File .\build.ps1`
  - Requires Lazarus 4.8 / FPC 3.2.2; finds `lazbuild.exe` via `$env:LAZBUILD`, else `C:\lazarus` or Program Files.
  - Fails fast if `lazarus-clash.exe` is running (linker cannot overwrite it).
  - Outputs `build\lazarus-clash.exe` (stripped), copies `core\` and both READMEs into `build\`, and packages `build\lazarus-clash-v1.0.1-win64.zip`.
- Direct IDE build: `C:\lazarus\lazbuild.exe .\src\lazarus-clash.lpi`; intermediates go to `build\lib\win64-x86_64\`.
- Version `1.0.1` is duplicated in `src/uutil.pas` (`APP_VERSION`), `build.ps1` (`$version`), and `README.md` — keep all in sync.
- Do not commit `build/` or `data/` (gitignored runtime/build artifacts).

## Architecture

- Entry point: `src/lazarus-clash.lpr` sets DPI awareness, enforces a single instance via mutex, starts `TMainForm`.
- Adding a new unit requires registering it in the `<Units>` list of `src/lazarus-clash.lpi` in addition to `uses`.
- Main modules:
  - `umain.pas` — `TMainForm`: page switching, timers, tray icon, wiring to core/jobs.
  - `umodel.pas` — records, `TAppSettings` / `TProfileStore` persistence (`data\settings.json`, `profiles.json`, `profiles\<id>.yaml`), line-based YAML inspection (`AnalyzeYaml`) and `BuildRuntimeConfig`.
  - `ucore.pas` — `TCoreManager`: core discovery/extraction, startup/validation, REST API calls, delay-test worker pool, geo data copy, Windows system proxy.
  - `uprofilejob.pas` — background subscription download/validation thread (`TProfileJob`).
  - `u*view.pas`, `ushell.pas` — pages and shell; `ucontrols.pas`, `udialogs.pas` — custom controls/dialogs; `ugfx.pas` — GDI+ helpers; `uutil.pas` — theme constants, icons, formatting, Win32/string helpers.
- Runtime directory layout is relative to the executable directory (`ExtractFileDir(ParamStr(0))`): `data\` with `settings.json`, `profiles.json`, `profiles\`, `runtime\config.yaml`, `work\`, `temp\`. Running the exe from `build\` therefore uses `build\data`.
- Core startup: `TCoreManager` merges the active profile YAML with settings into `data\runtime\config.yaml`, then runs `concord run -c data\runtime\config.yaml -d data\work` (working dir `data\work`; Concord copies the config to `data\work\config.yaml`). Profiles/edits are validated with `concord -t -c <file>`; success is `{"warnings":[...]}`, failure `{"error":"..."}`.
- Core discovery looks for `core\concord.exe` (plus fallbacks) or auto-extracts a root `concord-*.zip` into `core\`; `concord_tsnet.dll` must sit beside `concord.exe`. `core\geo\*` is copied into `data\work` on init/start when missing or older.

## Conventions and gotchas

- Every `.pas`/`.lpr` uses `{$mode objfpc}{$H+}` and `{$codepage utf8}`. Source strings are UTF-8; convert to UTF-16 before Win32 `W` APIs (`UTF8Decode` / `PWideChar`) as existing code does.
- Never touch LCL controls from worker threads. Background threads (`TProfileJob`, `TDelayTester` / `TDelayWorker`) protect state with critical sections and are polled from main-thread `TTimer`s (`umain.pas`: 500 ms refresh, 80 ms task timer). Cancellation terminates the running child process (`curl`, `concord -t`).
- All drawing is custom GDI+: use `DIP()` / `DIPF()` (driven by `UiScale` / `InitUiScale`) for sizes and helpers from `ugfx.pas` / `uutil.pas` (including Segoe MDL2 Assets glyph constants), not raw pixel constants or LCL controls.
- `umodel.pas` YAML handling is deliberately line-based, not a full YAML parser. `BuildRuntimeConfig` removes keys listed in `IsStrippedKey` (ports, controller, mode, log-level, secret, profile, etc.) and `dns.listen`, then injects settings. Avoid introducing full-YAML reserialization that reorders/strips unknown sections.
- System proxy writes `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings` and backs up the prior values into `settings.json` (`prev_proxy_*`); restore paths run on disable, core stop, config restart failure, exit, and stale-proxy recovery. Preserve this backup/restore pairing when editing `ucore.pas`.
- External commands are launched via `TProcess` with `poNoConsole`: system `curl.exe` (downloads), `tar.exe` / PowerShell (zip extraction, unlabelled gzip/zlib decompression), and `concord`. Keep network/validation work off the UI thread.
- Test individual YAML edits with the bundled core before saving in code: `core\concord.exe -t -c <file>`. A runtime config load failure can make Concord silently fall back to built-in defaults; `ucore.pas` detects this via log markers (`config apply failed` / `built-in default`).
