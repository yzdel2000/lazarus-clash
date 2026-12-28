# lazarus-clash

[English](README.md) | **简体中文**

基于 **Lazarus / Free Pascal (LCL Win32)** 开发的类 Clash 桌面代理客户端，内置 **Concord v0.1.1.3** 核心（来自 `concord-v0.1.1.3-x86_64-pc-windows-msvc.zip`）。

界面采用深色主题与 GDI+ 抗锯齿绘制，全部功能使用原生 Pascal 代码实现，不依赖 WebView、Electron 或额外的运行时。

---

## 功能特性

- **核心管理**：自动发现 / 解压 Concord 核心（`core\concord.exe` 与 `core\concord_tsnet.dll`），启动、停止、重启、自动启动，实时采集核心输出日志，异常退出自动检测。
- **启动保护**：核心以 `concord run -c data\runtime\config.yaml -d data\work` 启动；如果 Concord 因配置无法应用而回退到内置默认配置，客户端会识别该状态并中止启动、清理进程。
- **仪表盘**：核心状态、规则 / 全局 / 直连模式切换、下载 / 上传速度、实时流量曲线（60 秒）、活动连接数、核心进程 Working Set 内存占用、运行时长。
- **代理**：代理组卡片与节点网格，手动选择节点，单节点 / 分组 / 全部测速，延迟标签（绿 / 黄 / 红 / 超时），配置中定义的组顺序，全局模式下的 `GLOBAL` 组；节点选择由 Concord 的 `selected.bin` 持久化。
- **订阅 / 配置**：
  - 新建配置（模板）、导入本地 YAML、通过 URL 下载订阅；
  - **异步下载与校验**：URL 导入和更新都在后台线程执行，右下角显示非模态任务卡片（阶段、耗时、进度动画、取消按钮），期间可自由切换页面，取消会终止 `curl` / `concord -t` 子进程；
  - **兼容 FlClash 的下载策略**：核心运行时优先走本机混合代理（回环地址直连）；User-Agent 支持设置，失败时自动按 `clash-verge` → `ClashforWindows` → 浏览器 UA 重试；支持 gzip / zlib 传输压缩（含未声明 `Content-Encoding` 的响应）、Base64 包装的 Clash YAML、HTML 错误页识别；
  - **内置地理数据**：`core\geo` 自带 `geoip.metadb` / `geosite.dat` / `geoip.dat` / `ASN.mmdb`，启动时自动复制到 `data\work`，避免 Concord 首次校验或启动含 `GEOIP` / `GEOSITE` 规则的订阅时无法加载地理数据；
  - **订阅流量信息**：导入或更新订阅时保存 `Subscription-Userinfo` 响应头中的上传 / 下载 / 总量 / 到期时间，在「订阅」页的配置卡片上显示已用流量、剩余流量与到期日期（到期或接近用尽时变色提示）；
  - 编辑 YAML（`Ctrl+Enter` 保存，`concord -t -c` 校验后才写入）；
  - 启用 / 切换配置并在核心运行时自动重启、更新远程订阅、删除配置；
  - **自动刷新与测速**：核心启动成功后自动刷新当前启用的远程订阅一次（通过后台任务下载并校验，完成后重启核心应用新配置）；每次刷新当前启用的订阅（手动更新、核心启动自动刷新或定时自动更新）成功后自动对全部节点执行一次测速；
  - **定时自动更新订阅**：订阅页顶部有「自动更新订阅」开关（**默认关闭**）与间隔输入框（**默认 720 分钟**，可设 5–43200 分钟，仅允许输入数字）；开启后输入框变为只读并显示当前生效的间隔（需先关闭开关才能修改间隔）；开启后按间隔依次自动刷新全部带订阅链接的配置（当前启用的优先），与手动下载任务共用同一后台任务卡片并串行执行，任务进行中会顺延到当前任务结束后开始；点击任务卡片「取消」会中止当前任务并清空待更新的队列；修改后立即保存到 `data\settings.json`（`auto_update_sub` / `auto_update_minutes`）；
  - 显示代理数 / 分组数 / 规则数、更新时间与来源。
- **系统代理**：一键开启 / 关闭 Windows 系统代理；开启前自动备份原有注册表代理配置，停止核心、退出软件或异常退出恢复时还原，不影响其他代理客户端配置。
- **系统托盘**：常驻托盘图标，右键菜单提供 `显示`、`规则`、`全局`、`直连`、`系统代理`、`退出`；单击或双击图标可恢复主窗口，关闭主窗口默认隐藏到托盘继续运行。
- **连接**：实时活动连接列表，显示主机、目标、网络、规则、链路（已按链路顺序展示并清理 Emoji）、上下行流量，支持单条关闭与全部关闭。
- **规则**：规则列表、类型中文标签、内容、策略与命中计数，支持关键字搜索和滚轮翻页。
- **日志**：实时显示核心 stdout/stderr 与客户端事件，识别 Concord 的 `[INFO]` / `[WARNING]` / `[ERROR]` 行；暂停滚动、清空日志，最多保留 2500 行。
- **设置**：混合端口、控制端口、控制接口 Token（9090，明文显示并可一键复制）、允许局域网、代理局域网与 Tailscale 地址（默认关闭）、日志等级、延迟测试地址、订阅下载 User-Agent、自动启动核心、随系统启动、自动启用系统代理；可一键打开数据 / 配置 / 核心目录。
- **细节**：高 DPI 适配（按系统 DPI 缩放，界面清晰）、单实例保护、模态对话框 / Toast 通知、错误校验与中文提示、代理 / 规则名称中的 Emoji 自动清理为可读文本。

---

## 快速开始

1. 直接运行程序目录下的 `lazarus-clash.exe`（Windows 10 / 11 x64）。
2. 首次启动会在程序目录自动创建 `data\`，生成默认配置并自动启动 Concord 核心（默认混合代理端口 `127.0.0.1:7890`，控制接口 `127.0.0.1:9090`）。
3. 点击右上角 **系统代理** 开关即可接管 Windows 系统代理；随后可在「订阅」页导入自己的 YAML 配置或订阅链接。
4. 点击窗口关闭按钮会隐藏到系统托盘并继续运行；在托盘图标右键菜单中选择 **退出** 时才会关闭系统代理、恢复原有 Windows 代理设置并停止核心。

> 无需管理员权限即可使用系统代理模式。程序未签名，首次运行如遇 SmartScreen 提示请选择“仍要运行”。

### 运行目录结构

```text
lazarus-clash.exe                       主程序
core\concord.exe                        Concord 核心
core\concord_tsnet.dll                  Concord 运行库（须与 concord.exe 同目录）
core\dist.json                          Concord 发行信息（提供版本号）
core\LICENSE / THIRD_PARTY_NOTICES.md   Concord 发行许可文件
core\geo\                               内置地理数据（geoip.metadb / geosite.dat / geoip.dat / ASN.mmdb）
concord-v0.1.1.3-x86_64-pc-windows-msvc.zip  原始核心发行包（可作为自动解压来源）
README.md
build.ps1                               源码构建脚本
data\                                   运行时生成
  settings.json                         客户端设置
  profiles.json                         配置清单
  profiles\<id>.yaml                    各配置文件
  runtime\config.yaml                   注入运行参数后的运行时配置源文件（传给 concord -c）
  work\                                 Concord 工作目录（配置副本、selected.bin、地理数据、缓存等）
    config.yaml                         Concord 启动时从 runtime\config.yaml 复制并拥有的配置
  temp\                                 下载 / 校验临时文件
src\                                    全部 Pascal 源码与 Lazarus 工程
  lazarus-clash.lpi / lazarus-clash.lpr 工程文件
  appicon.res                           应用图标资源（编译时合并到 exe，供窗口和系统托盘使用）
  appicon.ico                          应用图标源文件
  umain.pas                             主窗体、业务流程
  ucore.pas                             核心进程管理、REST API、系统代理、测速线程池、地理数据复制
  uprofilejob.pas                       订阅下载 / 校验后台线程（UA 重试、代理、解压、取消）
  umodel.pas                            配置 / 设置 / 配置存储、YAML 分析与运行时配置生成
  u*dview.pas / ushell.pas 等           各页面与界面壳层
  ucontrols.pas / udialogs.pas          Flat 按钮、开关、Toast、模态对话框
  ugfx.pas                              GDI+ 扁平 API 封装（圆角、渐变、圆形、折线等）
  uutil.pas / ubaseview.pas             工具函数、主题色、基础视图、命中区域
```

如果 `core\concord.exe` 不存在，程序启动时会查找程序目录中的 `concord-*.zip`，用系统 `tar.exe`（或 PowerShell `Expand-Archive`）解压到 `core\`。`concord.exe` 必须与 `concord_tsnet.dll` 位于同一目录。

### 构建输出目录

`build.ps1` 的所有生成结果统一输出到 `build\`：

```text
build\
  lazarus-clash.exe                       主程序
  README.md
  core\                                   运行所需 Concord 核心与地理数据
  lazarus-clash-v1.0.2-win64.zip          Release 压缩包
  lib\win64-x86_64\                       FPC 中间单元 / 对象文件
```

`build\` 目录本身即可直接运行 `lazarus-clash.exe`（首次运行会在 `build\data` 生成配置）；Release 压缩包内为带顶层目录 `lazarus-clash-v1.0.2-win64\` 的同类文件。

---

## 各页面说明

| 页面 | 说明 |
| --- | --- |
| 仪表盘 | 核心状态、模式切换、速率 / 连接 / 内存卡片、60 秒流量曲线与当前配置概览 |
| 代理 | 点击节点卡片切换（`Selector` 组）或测速（非手动组）；点击延迟标签单独测速；右上角“测速全部” |
| 订阅 | 新建、导入文件、从 URL 导入（可填名称并选择立即启用）、编辑、更新、启用、删除；异步任务显示在右下角卡片，可取消；顶部工具条下方提供「自动更新订阅」开关（默认关闭）与间隔分钟数输入框（默认 720，仅限数字，回车 / 失焦 / 切换开关时生效；开启后只读，需关闭开关再修改，范围 5–43200）；核心启动后自动刷新当前远程订阅，刷新成功后自动测速全部节点 |
| 连接 | 实时刷新活动连接，单条或全部关闭 |
| 规则 | 规则列表、类型与策略、命中次数、关键字搜索 |
| 日志 | 核心标准输出 / stderr 与客户端事件，暂停滚动 / 清空 |
| 设置 | 端口、控制接口 Token（9090，可一键复制）、局域网、代理局域网与 Tailscale 开关、日志等级、启动选项、延迟测试 URL、订阅下载 UA、目录入口 |

### 模式说明

- **规则模式**：按配置中的 `rules` 分流（默认）。
- **全局模式**：所有流量按 `GLOBAL` 组当前选择的节点转发。切换到全局模式后，请到「代理」页选择 `GLOBAL` 节点（默认指向 `DIRECT`）。
- **直连模式**：全部直连。

### 延迟测试

- 测试地址默认为 `https://www.gstatic.com/generate_204`，可在设置中修改。
- 测速通过 Concord 兼容 Clash 的 REST API `/proxies/{name}/delay?timeout=...&url=...` 完成，最多 4 个并发工作线程，单个超时 5 秒。
- `REJECT` / 被拒绝的节点会显示“超时”，属于正常现象。
- 结果会保存在内存中，并叠加 Concord 返回的历史延迟；重启核心后内存缓存清空，但自动测速组仍会显示核心记录的历史延迟。
- 每次刷新当前启用的订阅（手动更新或核心启动后的自动刷新）成功应用后，会在后台自动触发一次全部节点测速；若上一次测速任务尚未结束，会等其结束后再开始。

---

## 与 Concord 核心的集成

lazarus-clash 使用 Concord 提供的 Clash 兼容控制器接口：

- `GET /version`、`GET /proxies`、`GET /rules`、`GET /connections`、`GET /configs`
- `GET /proxies/{name}/delay?timeout=<ms>&url=<url>`
- `PUT /proxies/{group}`（切换节点）、`PATCH /configs`（切换 `mode`）
- `DELETE /connections/{id}`、`DELETE /connections`（关闭连接）
- 控制器密钥通过 `Authorization: Bearer <secret>` 校验
- 该 Token 即「设置」页的「控制接口 Token（9090）」：输入框明文显示当前令牌，右侧「复制」按钮把输入框内容写入剪贴板（复制的是当前输入值，修改后需点击「保存并应用」才会写入 `settings.json` 并在重启核心后生效）

说明：

- `/connections` 的 `memory` 字段不是进程真实驻留内存，仪表盘改为通过 Win32 `GetProcessMemoryInfo` 读取 `concord.exe` 的 Working Set。
- 配置校验使用 `concord -t -c <file>`；失败时解析 `{"error":"..."}`，成功时接受 `{"warnings":[...]}`。
- 核心日志为 `[INFO]` / `[WARNING]` / `[ERROR]` 文本格式，客户端按前缀着色分类。
- Concord 在配置无法应用时可能回退到内置默认配置并继续运行，客户端会在启动阶段检测 `config apply failed` / `built-in default` 日志并判定启动失败。
- 节点选择持久化在 `data\work\selected.bin`。

---

## 订阅下载与校验（兼容 FlClash 的做法）

URL 导入与更新由 `src\uprofilejob.pas` 中的后台线程完成，主线程只通过 80ms 任务定时器轮询状态并刷新右下角任务卡片。

1. **网络路径**
   - 若核心正在运行且目标主机不是回环地址，第一步通过本机混合代理 `http://127.0.0.1:<mixed-port>` 下载（与 FlClash 一致，解决订阅地址直连不可达的问题）；
   - 代理失败时再自动尝试直连；直连时传入 `--noproxy *`，避免被环境中残留的 `http_proxy` / `https_proxy` 干扰。
2. **User-Agent**
   - 优先使用「设置 → 订阅下载 User-Agent」（默认 `clash-verge/v2.4.2`）；
   - 下载被拒绝或返回内容无法通过校验时，依次回退 `ClashforWindows/0.19.23` 与桌面浏览器 UA；
   - DNS / 连接超时等网络层错误不会反复更换 UA，避免失败等待过久。
3. **响应处理**
   - `curl --compressed` 处理带 `Content-Encoding: gzip/deflate` 的响应；
   - 对未声明压缩但内容为 gzip（`1F 8B`）或 zlib（`78 xx`）的响应，通过系统 PowerShell/.NET 解压；
   - 自动去除 UTF-8 BOM，识别并拒绝 HTML 登录页 / 错误页，给出明确原因；
   - 若下载内容不是 YAML 而是 Base64，先解码；解码结果是 Clash YAML 则继续校验并保存，是 `vmess://` 等节点分享链接则提示改用 Clash 格式订阅。
4. **校验**
   - 使用 `concord -t -c <临时文件>` 校验；失败后换下一个 UA / 传输方式重试；全部失败时弹出错误对话框并把完整原因写入日志页。
   - `core\geo` 中的地理数据会在核心初始化时复制到 `data\work`，因此带 `GEOIP` / `GEOSITE` 规则的真实订阅可以直接离线校验与启动。
5. **取消与退出**
   - 任务卡片上的「取消」会设置取消标记并终止当前 `curl` 或 `concord -t` 子进程，然后由主线程清理临时文件并提示「已取消订阅任务」；
   - 关闭程序时会先取消并等待后台任务结束，再关闭核心。
6. **任务期间的限制**
   - 同一时间只运行一个订阅任务；期间导入、更新、编辑、删除、新建配置以及保存设置会被暂时阻止（会给出 Toast 提示），但仪表盘、代理、连接、规则、日志等页面仍可正常使用。

---

## 运行时配置生成规则

每次启动核心时，程序会把当前启用的订阅 YAML 与客户端设置合并，写入 `data\runtime\config.yaml`，再以 `concord run -c data\runtime\config.yaml -d data\work` 启动 Concord。Concord 会将该配置复制为 `data\work\config.yaml` 并由核心接管。

以下顶层键会从原 YAML 中移除并由设置覆盖：

`port`、`socks-port`、`mixed-port`、`redir-port`、`tproxy-port`、`allow-lan`、`bind-address`、`mode`、`log-level`、`external-controller`、`external-controller-tls`、`external-controller-unix`、`external-controller-pipe`、`secret`、`profile`、`external-ui`、`external-ui-url`

其余内容（`proxies`、`proxy-providers`、`proxy-groups`、`rules`、`dns`、`tun`、`sniffer` 等）原样保留，因此：

- 订阅自带的端口、控制器、模式、密钥不会生效，统一以「设置」页为准；
- 节点、策略组、规则、DNS、TUN 等高级配置直接在 YAML 编辑器中维护；
- `profile.store-selected` 与 `profile.store-fake-ip` 会被设为 `true`；
- **代理局域网与 Tailscale 地址**（设置页开关，`settings.json` 字段 `proxy_lan_tailscale`，默认关闭）：开启后会在 `rules:` 列表最前面插入 4 条 `IP-CIDR` 规则——`192.168.0.0/16`、`10.0.0.0/8`、`172.16.0.0/12`、`100.64.0.0/10`（Tailscale / CGNAT），均带 `no-resolve`，策略取配置中 `MATCH` 规则使用的策略。这样访问这些网段的字面 IP 连接会走默认代理策略，而不是被订阅自带的 `DIRECT` 规则直连；域名规则与 DNS 行为不受影响。保存设置时若核心在运行会自动重启核心使其生效；若配置中没有 `MATCH` 规则则不注入；
- `dns.listen` 会从运行时配置中移除，避免订阅指定的 DNS 监听端口在 Windows 上被系统保留 / 排除（`WSAEACCES 10013`）或需要管理员权限（如 53 端口）而导致核心启动报错；核心内部 DNS 解析不受影响；
- 若订阅原配置依赖被移除键中的 YAML 锚点，需要自行调整配置。

> TUN 模式：程序不提供一键 TUN 开关，但不会删除订阅中的 `tun` 段。如确需 TUN，请自行准备 `wintun.dll` 并以管理员身份运行核心，相关风险由使用者自行承担。

---

## 系统代理实现与保护

- 写入位置：`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`
  - 开启：`ProxyEnable = 1`，`ProxyServer = 127.0.0.1:<混合端口>`，`ProxyOverride = <local>`
  - 并通过 `InternetSetOptionW` 广播设置变更与刷新。
- 开启前会把原有 `ProxyEnable / ProxyServer / ProxyOverride` 备份到 `data\settings.json`（`prev_proxy_*`）。
- 关闭系统代理、停止核心、切换配置重启失败、关闭软件时自动恢复备份并清理备份字段。
- 如果软件异常退出（例如被任务管理器结束）且未启用自动启动核心，下次启动时若检测到注册表仍指向本程序的混合端口，会主动关闭系统代理，避免断网。

---

## 从源码构建

环境：Windows x64、Lazarus 4.8（FPC 3.2.2，Win32/Win64 组件集）。

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

或手动执行：

```powershell
C:\lazarus\lazbuild.exe .\src\lazarus-clash.lpi
```

- 编译目标文件为 `build\lazarus-clash.exe`；
- `build.ps1` 会同步复制 `README.md`、`README.zh-CN.md` 与 `core\` 到 `build\`，并生成 `build\lazarus-clash-v1.0.2-win64.zip`；
- 编译完成后会调用 FPC 自带的 `strip.exe --strip-all`，产物约 3 MB（未 strip 的调试版约 29 MB）；
- 中间单元输出在 `build\lib\win64-x86_64\`；
- 图标资源 `src\appicon.res` 由 `src\appicon.ico` 生成（如替换图标，可用 `lazres src\appicon.res src\appicon.ico=APPICON` 重新生成）；资源名使用 `APPICON`，避免 LCL 启动时直接读取 PNG 压缩图标帧报错；`src\lazarus-clash.res` 是 Lazarus 自动生成的项目清单资源；
- 构建前请先关闭正在运行的 `lazarus-clash.exe`，否则链接器无法覆盖可执行文件。

工程也可以直接用 Lazarus IDE 打开 `src\lazarus-clash.lpi`。界面全部由代码创建，没有 `.lfm` 窗体文件。

---

## 已知限制与说明

- 仅支持 Windows x64（依赖 Win32 API、GDI+、WinINET 注册表系统代理、系统自带 `curl.exe` 与 `tar.exe`；Windows 10 1803 及以上均自带 curl / tar）。
- 功能范围受 Concord 核心能力限制；Mihomo 特有而 Concord 不支持的特性不会生效，不支持的节点类型可能被 Concord 标记为 warning 并隔离（quarantined）。
- `concord -t` 对仅能隔离部分节点的情况可能返回退出码 0 和 `warnings`，此时配置会被视为可用。
- 无 TUN 一键开关 / 服务模式（原因见上）。
- 关闭主窗口会隐藏到系统托盘继续运行；需要完全退出时请使用托盘菜单「退出」，届时才会停止核心并清理系统代理。
- 不支持开机启动时自动隐藏到托盘或启动参数静默启动。
- 不支持配置重命名（可通过 YAML 编辑器修改内容；名称来自文件名或 URL 导入时填写）。
- 远程订阅会在核心启动后自动刷新当前启用的订阅一次，也支持手动更新；定时自动更新默认关闭，需在「订阅」页开启并设置间隔（默认 720 分钟，最小 5 分钟、最大 43200 分钟），且只能刷新带订阅链接的配置（本地导入 / 新建的配置没有 URL，不会被自动更新）。
- 不支持把 Base64 节点分享链接（`vmess://` / `vless://` / `ss://` 等）转换为 Clash YAML；若服务商只返回这种格式，请切换为 Clash 订阅或在 FlClash 等支持链接转换的客户端中导入。
- 连接页、规则页只读；连接不支持按进程 / 主机筛选或排序。
- 日志页不支持搜索与级别过滤，仅暂停 / 清空；超长行会横向截断。
- 节点名称 / 规则策略中的 Emoji 在界面中会被清理为纯文本显示（底层配置与 API 交互仍使用原始名称）。
- Concord 启动需要 `concord_tsnet.dll` 与 `concord.exe` 同目录；若 `data\work` 缺少地理数据文件且配置使用 `GEOIP` / `GEOSITE`，核心可能无法应用配置，客户端会判定启动失败并显示日志。
- 程序未做代码签名，部分安全软件可能误报；可自行用 Lazarus 重新编译。

---

## 故障排查

| 现象 | 排查方式 |
| --- | --- |
| 点击启动核心失败 | 查看「日志」页最后几行；常见原因：端口被占用、YAML 语法错误、地理数据缺失、`concord_tsnet.dll` 缺失或配置无法应用 |
| 提示“核心配置加载失败” | Concord 已回退到内置默认配置（所有连接会被拒绝）；检查「日志」页中的 `[ERROR]` 行并修正配置 |
| 导入 / 编辑配置被拒绝 | 程序会先调用 `concord -t -c <临时文件>` 校验，对话框会展示 Concord 返回的错误信息 |
| 系统代理开关点不动或提示“请先启动核心” | 设计如此：核心未运行时不允许开启系统代理；请先启动核心 |
| 开启系统代理后无法上网 | 确认核心正在运行、混合端口未被其他程序占用、Windows 设置中的代理未被安全软件改写；关闭系统代理即可恢复原设置 |
| 节点测速全部超时 | 检查延迟测试地址是否可访问、订阅节点是否有效、本机网络 / 防火墙设置；`REJECT` 节点超时属于正常 |
| 日志页没有核心输出 | 确认核心成功启动；核心标准输出 / stderr 通过管道实时读取，校验失败或进程提前退出时也会在日志中显示 |
| 启动时报找不到核心 | 确认 `core\concord.exe` 与 `core\concord_tsnet.dll` 存在，或将 `concord-*.zip` 放在程序根目录让程序自动解压 |

---

## 第三方组件

- **Concord** v0.1.1.3（`concord-v0.1.1.3-x86_64-pc-windows-msvc.zip`）— 核心二进制与运行库由用户提供的发行 zip 解压而来；许可与第三方声明见 `core\LICENSE`、`core\THIRD_PARTY_NOTICES.md`。
- **Lazarus / Free Pascal / LCL** — 编译器与组件库，遵循其各自的开源许可。
- **GeoIP / GeoSite 数据**（`core\geo`）— 来自 MetaCubeX 规则数据集的 GeoIP / GeoSite / ASN 数据库，遵循其原始开源许可；用于 `GEOIP` / `GEOSITE` 规则的分流与离线校验。
- 界面绘制与全部业务代码为本项目原创。
