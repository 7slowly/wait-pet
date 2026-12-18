# WaitPet

一个可自定义的桌面宠物：平时安静地待在屏幕角落，点击它就会弹出拼写单词卡，等 Agent 回复的间隙背单词。提供 macOS 原生版（`Sources/WaitPet`）与 Electron 版（`desktop/`，面向 Windows 打包，也可在本机 macOS/Linux 运行）。

> 这是独立的 Mac 应用，不复用 DSH 插件的浮层，也不要求本机运行 DeepSeek Harness；DSH 插件（dsh-plugins 仓库的 `wait-words`）与它是两个并列的实现，共用同一份词库 JSON 格式。

## 状态

- **单实例约定**：安装的原生 App 与 `desktop/` 的 Electron 调试版不会同时出现两个菜单栏图标。Electron 侧有 `requestSingleInstanceLock()` 与「原生 App 在跑就拒绝启动」（`WAITPET_ALLOW_DEV=1` 可覆盖，冒烟测试用 `WAITPET_TEST_NO_TRAY=1` 干脆不建托盘）；原生 App 启动时也会终止残留在本仓库 `desktop/node_modules/electron/dist/Electron.app` 路径下的调试实例。
- 技术栈：Swift 6 + AppKit（SwiftPM 可执行目标，无 Xcode、无第三方依赖），用一个脚本拼 `.app` 并 `codesign -s -` ad-hoc 签名。
- 当前版本 0.1.x：内置小鲸鱼矢量宠物 + 菜单栏/托盘常驻 + 全局热键 + 点击宠物弹卡 + 拼写/口语/中英双语 + 词库热加载 + 设置窗口（缩放/透明度/主题色/图集/触发选项）+
  **Petdex（petdex.dev）宠物导入**：本地目录 / 在线 slug / zip 包格式，二维 8×9 或 8×11 图集 + 九状态动画；以及默认关闭、只读角标的「新消息感应」。
- 平台：macOS 13+ arm64 原生版已验证构建与启动。Windows 版在 [desktop/](<desktop>) 用 Electron 实现，`electron-builder` 可产出 NSIS x64 安装包；本机已验证 Electron 应用能启动并创建词库，Windows 产物本身未在 Windows 实机运行过。

## 应用图标与许可

应用图标是 Q 版「DeepSeek 鲸鱼娘」形象（蓝发、白色荷叶边女仆头饰、鲸鳍耳、呆毛、围裙小鲸鱼、鲸尾），由 [scripts/make-icon.py](<scripts/make-icon.py>) 从 [Resources/whale-girl-source.png](<Resources/whale-girl-source.png>) 生成 `AppIcon.png` / `AppIcon.icns`，同时用于 Electron 的 `build/icon.png` / `icon.ico`。

素材裁剪自 [DeepSeek 鲸鱼娘 · 角色图集](https://iphsiibl.github.io/deepseek-whale-girl-gallery/) 的 `sheets/01-chibi-character-sheet.png`（整理者 Iphsiibl），按 [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) 使用：**署名、非商业、相同方式共享**。图标及其衍生部分同样按该许可共享；仓库其余代码不受此限制。若要商用或再分发，请自行替换图标或取得权利人授权。

## 构建与运行

```bash
./scripts/build-app.sh          # 产物：.build/WaitPet.app
open .build/WaitPet.app         # 首次打开（ad-hoc 签名）
```

当前机已构建在 `dsh` 工作区：`/Users/lukachihanbao/Study/wait-pet/.build/WaitPet.app`。也可以直接 `swift build` 只编译可执行文件。

## 使用

| 操作 | 说明 |
| --- | --- |
| 点击宠物 | 弹出 / 收起单词卡；拖动可移动（松手后吸附屏幕左右边缘） |
| 右键宠物 | 开始拼写 / 自定义… / 重新加载词库 / 退出 |
| 菜单栏 🐳 | 显示或隐藏单词卡、切换模式、打开自定义、重载词库、退出 |
| `Ctrl+Option+V` | 全局热键呼出或隐藏单词卡（macOS 原生版 Carbon 注册，无需辅助功能授权；Electron 版用 `globalShortcut`） |
| 导入宠物 | macOS：菜单栏 / 右键 / 设置窗口的「导入 Petdex 宠物…」；Windows：托盘「导入 Petdex 宠物…」 |
| 新消息感应 | 设置窗口或菜单开启后，只读指定 App 窗口标题里的未读数字；有新数字时宠物挥手（默认关闭，见下文） |
| 卡片 `↻` / `中·双语·EN` / `单词·口语` / `×` | 强制重载词库 / 循环切换释义语言 / 切换词库模式 / 隐藏 |
| 拼写输入 | `Backspace`/`Delete` 退一个字母，`Enter` 清空，`Tab` 看答案，`Esc` 隐藏；口语模式自动跳过空格 |

## 自定义

配置文件：`~/Library/Application Support/WaitPet/pet.json`（存在即用，改完重启或改设置后生效），共 15 项：

| 键 | 默认 | 说明 |
| --- | --- | --- |
| `name` | `小鲸灵` | 宠物名字 |
| `accentColor` | `#5279D8` | 主题色（内置小鲸鱼的填充色） |
| `scale` | `1.0` | 宠物尺寸倍率 0.5–2.0 |
| `opacity` | `1.0` | 整体不透明度 0.3–1.0 |
| `alwaysOnTop` | `true` | 是否置顶 |
| `snapToEdges` / `draggable` | `true` | 拖动后吸边 / 是否可拖 |
| `clickShowsCard` | `true` | 点击是否弹卡 |
| `idleTriggerSeconds` | `0` | 键鼠空闲 N 秒自动弹卡（0 关闭；用 `CGEventSource` 计时，无需授权） |
| `hotkeyEnabled` | `true` | 是否启用全局热键 |
| `atlasPath` | `""` | 可选 PNG 单行帧条路径（旧版自定义方式）；留空用内置小鲸鱼 |
| `petdexSlug` | `""` | 当前 Petdex 宠物 slug，非空时优先于 `atlasPath` |
| `petdexDir` | `""` | 额外的本地宠物根目录 |
| `frameWidth` / `frameHeight` / `framesIdle` | `192` / `208` / `6` | 帧条单帧尺寸与横向帧数 |

设置窗口（菜单栏 🐳 → 自定义…，或右键宠物）提供上述所有字段的表单：文本框、滑条、复选框和 PNG 选择器。

**换宠物外观**：在设置里选择一张 PNG 横向帧条（每帧等宽），按帧自动轮播；留空则用内置的圆滚滚小鲸鱼。后续接 `capguy-pet-run` 的 8×9 图集（192×208、9 状态）只需改 `PetRenderer` 的帧切分，不需要动交互代码。

## 词库

首次启动会把随包词库合并写到 `~/Library/Application Support/WaitPet/words.json`（90 个单词 + 40 条口语表达，来自 `dsh-plugins` 同款手工整理数据）。格式：

```json
{ "words": [{ "word": "abandon", "zh": "v. 放弃", "en": "to give up completely" }],
  "phrases": [{ "word": "What's up", "zh": "最近怎么样；怎么了", "en": "casual greeting" }] }
```

运行时还会兼容裸数组（会被当成 words）以及 qwerty-learner 的 `{name, trans:[...]}` 形状。文件改动由 `DispatchSource` 监听、0.4 秒防抖后热加载；也可点菜单「重新加载词库」或卡片 `↻`。

## 导入 Petdex / Codex 宠物

[petdex.dev](https://petdex.dev) 是编程 agent 的公开动画宠物图库。它的宠物包格式与本项目（以及 `capguy-pet-run` 的图集规格）一致：

```text
<slug>/
├── pet.json             id / displayName / description / spriteVersionNumber / spritesheetPath
└── spritesheet.webp     （或 .png）8×9 = 1536×1872，v2 8×11 = 1536×2288；每帧 192×208
```

九个状态行顺序：`idle`(0) / `running-right`(1) / `running-left`(2) / `waving`(3) / `jumping`(4) / `failed`(5) / `waiting`(6) / `running`(7) / `review`(8)；v2 多出的两行留给消费方。

### 最省事：直接用官方 CLI

在终端跑官方命令即可，应用会自动发现并切换（每 3 秒扫一次 `~/.codex/pets/`、`~/.petdex/pets/` 和应用自己的 `pets/`）：

```bash
npx petdex@latest install shinchan
```

不用打开任何导入窗口。想关掉自动切换：菜单栏 `🐳` → 取消「自动切换到新安装的 Petdex 宠物」（配置 `petdexAutoSwitch`，默认 `true`）；「打开 Codex 宠物目录…」可直接打开该目录。

「导入 Petdex 宠物…」的输入框也接受**整条命令**：`npx petdex@latest install shinchan`、`npx petdex install shinchan`、宠物页链接 `https://petdex.dev/pets/shinchan`、安装链接、或纯 slug，都会解析出 slug 后下载并启用（Electron 导入窗口同样支持）。

### 三种导入方式

| 方式 | 入口 | 落到哪里 |
| --- | --- | --- |
| 在线 slug / 命令 | 「导入 Petdex 宠物…」输入 `boba` 或整条 `npx petdex@latest install shinchan` | 读 [公开 manifest](https://petdex.dev/api/manifest)（缓存到本地），下载 `spritesheetUrl` + `petJsonUrl` 到 `~/Library/Application Support/WaitPet/pets/<slug>/`（Windows：`%APPDATA%\WaitPet\pets\`） |
| 本地目录 | 「导入本地目录…」选含 `pet.json` + `spritesheet` 的文件夹 | 把该目录的父目录写进 `petdexDir`，slug 写进 `petdexSlug` |
| 已安装宠物 | `~/.codex/pets/`（`npx petdex install <slug>` 的产物）、`~/.petdex/pets/`、应用自己的 `pets/` 目录自动被扫描 | macOS 设置窗口 / 托盘菜单切换；Electron 导入窗口有「切换已安装的宠物」下拉框 |

也可用 [安装脚本](https://petdex.dev/install/boba) 自己放好目录；新出现的宠物会被自动切换（或手动在菜单/下拉框里选）。

### 九状态如何联动

| 状态行 | 触发 |
| --- | --- |
| `idle` | 待机（默认） |
| `waiting` | 卡片弹出、正在等待你拼写 |
| `waving` | 点击宠物、热键呼出、导入成功 |
| `jumping` | 拼对一个词 |
| `failed` | 拼错 / 导入失败 |
| `review` | 收起卡片（短暂，之后回 `idle`） |
| `running-left` / `running-right` | 左右拖动宠物 |

帧率固定约 1 秒/帧，帧数按图集列数（8）与 [Codex pet 规格](https://github.com/crafter-station/petdex#pet-package-format) 的每状态帧数取较小值；v2 的 8×11 图集会多出两行备用。

### 版权与分发

Petdex 明确说明[宠物素材归各自提交者所有、是用户投稿的同人图](https://github.com/crafter-station/petdex#pet-ip-and-takedowns)。所以本仓库与安装包**不附带任何第三方图集**，导入只下载到你本机、仅在本机使用；manifest 缓存在应用数据目录。要分发请自行确认对应宠物的许可或权利人授权。
## 盯盘模式（westock CLI，默认关闭）

通过本机 `westock` CLI（腾讯自选股数据接口）轮询客观行情，把涨/跌/异动映射到 Petdex 九状态动画：

| 情况 | 宠物状态 |
| --- | --- |
| 涨跌幅 ≥ `alertPercent` | `jumping` |
| 涨跌幅 ≤ -`alertPercent` | `failed` |
| 半阈值异动或量比 ≥ 2.5 | `waving` |
| 横盘 | `idle` / `waiting` |

- 数据源：`westock quote sh588000,sh512480,sz159949`（科创50ETF华夏 / 半导体ETF国联安 / 创业板50ETF华安，支持批量、代码必须带 `sh/sz/bj/hk/us` 前缀），输出结构化 Markdown 表；[Sources/WaitPet/QuoteWatcher.swift](<Sources/WaitPet/QuoteWatcher.swift>) 与 [desktop/src/quotes.js](<desktop/src/quotes.js>) 只解析固定列。GUI App 不继承 shell PATH，会自动探测 `~/.local/bin/westock` 等，也可用 `westockPath` 指定。
- 配置：`quoteWatcherEnabled`（默认 `false`）、`watchlist`（默认 `sh588000,sh512480,sz159949`）、`quotePollSeconds`（30–600，默认 60）、`alertPercent`（默认 2.0）、`quoteTradingHoursOnly`（默认 `true`，只在 A 股交易日 9:15–11:35 / 12:55–15:10 轮询）、`westockPath`。
- 入口：macOS 菜单栏 `🐳` →「盯盘模式（westock 行情）」/「立即刷新行情」/「行情快照」子菜单；设置窗口里有全部字段。Electron 托盘菜单同样有勾选框与快照子菜单。菜单栏图标显示涨跌幅最大的那只，如 `🐳 +1.32%`。
- **点击宠物的交互**：弹出的卡片顶部有一行行情摘要（三只涨跌幅），点卡片上的「行情」按钮切到完整行情面板（名称 / 现价 / 涨跌幅），点「单词」或「口语」回到拼写；行情面板打开时会立即刷新一次数据。每张卡片都随轮询更新，键盘拼写键在行情视图下不生效。
- **选中一只让宠物展示**：在行情面板点某一行即选中（高亮，再点一次取消），选中代码存进 `selectedQuote`。宠物上方浮出小标签显示该只「名称 / 现价 / 涨跌幅」，菜单栏图标与 tooltip 也跟着它走；不选中时仍显示波动最大的那只。标签跟随宠物拖动、使用与宠物相同的高层级（全屏可见），关闭盯盘则隐藏。
- 边界：**只做客观行情提醒，不构成投资建议**；不代下单、不上传持仓、不落盘行情数据。行情可能有延迟，以交易所官方为准；工作电脑请先确认公司合规要求。同花顺官方 iFinD 需付费授权，本项目没有逆向或抓取同花顺客户端接口。
## 全屏 / 多桌面显示

macOS 原生全屏会把 App 放进独立 Space，普通 `.floating`（level 3）浮窗会被那个 Space 挡住。因此宠物窗与卡片窗都用 `NSWindow.Level.popUpMenu`（101）+ `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`（本应用是 `LSUIElement` 菜单栏 App，允许 `fullScreenAuxiliary`），这样可以浮在别的 App 全屏画面与其它桌面之上。Electron 版在 macOS 上调用 `setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true })` 并把 `alwaysOnTop` 级别提到 `pop-up-menu`。

把自定义里的「始终置顶」关掉就会退回 `.normal`，此时全屏 Space 不再显示宠物，这是预期行为。若个别 App 的全屏层级仍压过它，可把 `overlayLevel` 提到 `NSWindow.Level.screenSaver`（1000）。

## 新消息感应（只读元信息，默认关闭）

宠物不会变成「监听电脑上所有消息」的监控器。这一版只做**显式开启、只读元信息**的轻量联动：

- macOS 原生版：[Sources/WaitPet/UnreadWatcher.swift](<Sources/WaitPet/UnreadWatcher.swift>) 在用户显式授予 **系统设置 → 隐私与安全性 → 辅助功能** 后，只读取配置里点名 App 的**窗口标题**，用正则提取 `(3)` / `（3）` / `[3]` / `未读 3` / `3 条未读` 这类角标数字并累加；**不读消息正文、不读 AX 文本控件、不读聊天数据库、不联网、不落盘**。未授权时完全静默、不反复弹授权框。
- 数字增加时宠物切到 `waving` 挥手（约 1.3 秒后回到 `idle` / `waiting`），菜单栏图标显示 `🐳 3` 之类的计数；清零后回到待机。
- 配置：`unreadWatcherEnabled`（默认 `false`）、`unreadApps`（默认 `企业微信,微信,WeChat,WeCom`）、`unreadPollSeconds`（2–60，默认 3）。设置窗口里有勾选框、App 名、轮询秒数与「请求辅助功能授权…」按钮；菜单栏与宠物右键菜单都能开关。
- Windows / Electron 版：[desktop/src/unread.js](<desktop/src/unread.js>) 只在 Windows 上通过 PowerShell 读**可见窗口标题**（同样只取角标数字），托盘菜单有勾选框；macOS/Linux 的 Electron 构建不做这个，交给原生版。

**边界**：这不是「监听所有消息」。工作电脑上用企业微信前请先确认公司合规要求；客户端标题格式不同可能识别不到未读数（识别不到就是 0，不会去抓正文）。更稳妥的正规做法是走企业微信官方机器人 / 应用消息 API 推事件。

## 与 DSH 的关系

- 本应用完全独立；DSH 插件 `wait-words`（同账号的 `dsh-plugins` 仓库）是另一形态：装在 DSH 里、由 `useSessions` 判定会话运行态、渲染在 `shell.overlay`。
- 两者共享 `data/words.json` / `data/phrases.json` 格式：本仓库 [Resources/words.json](<Resources/words.json>)、[Resources/phrases.json](<Resources/phrases.json>) 即拷贝自该插件。
- 下一步若要「只在 DSH 回复时弹」：在 `AppController.idleTick()` 里按 `~/.dsh/sessions/**/*.jsonl.zstd` 的 mtime 判活跃，或保留现在的空闲/热键/点击触发。

## Windows / 跨平台版（desktop/）

[desktop/](<desktop>) 是同一产品的 Electron 构建：透明无边框宠物窗 + 无边框卡片窗 + 托盘图标 + `globalShortcut`（默认 `CommandOrControl+Alt+V`）+ 同样的单词/口语/中英双语与输入键位。

```bash
cd desktop
npm install
npm run start                    # 本机（macOS/Linux/Windows）直接跑 Electron
npm run pack:win                 # 交叉产出 dist/WaitPet Setup 0.1.0.exe（NSIS x64）
npm run pack:dir-win             # 只出 dist/win-unpacked 免安装目录
```

- Windows 配置文件在 `%APPDATA%\WaitPet\pet.json`，词库在 `%APPDATA%\WaitPet\words.json`（首次启动会把随包词库写进去）。
- 与原生版差异：没有宠物右键菜单（改 `pet.json` 后重启，或用托盘「导入 Petdex 宠物…」窗口）；空闲触发用渲染层的活动事件计时；macOS 上会跳过全局热键注册（`Cmd+Option+V` 与系统冲突）；新消息感应仅 Windows 有（PowerShell 读窗口标题），非 Windows 保持静默。
- Petdex 导入同样支持：托盘菜单打开导入窗口（在线 slug、选择本地目录、切换已安装宠物），`src/petdex.js` 负责 manifest / 图集尺寸解析 / 九状态，`src/pet.js` 用 CSS `background-position` 切二维图集。
- 若想换成更轻的原生 Windows 实现，可选路线对比：

| 路线 | 窗口/浮层 | 宠物与动画 | 热键 | 代价 |
| --- | --- | --- | --- | --- |
| Tauri 2（Rust + WebView） | 透明无边框窗口，`set_ignore_cursor_events` 做点击穿透 | Web 侧 CSS/Canvas/SVG 渲染图集 | `global-shortcut` 插件 | 跨 macOS/Windows/Linux 一套代码；要装 Rust 工具链（本机未装）；包体小 |
| .NET 8 + WPF/Avalonia | `AllowsTransparency` 无边框窗或 Win32 分层窗口 | WPF `Image` 帧动画 / Avalonia 跨平台 | `RegisterHotKey` | 原生性能好、Windows 体验最佳；两份 UI 需分别写，macOS 要 Swift 或 Avalonia 一份 |
| Electron | frameless 透明窗口 + `setIgnoreMouseEvents` | DOM/Canvas 渲染 | `globalShortcut` | 最快复用 Web 经验；包体 ~100MB+、内存占用高 |

macOS 原生版用最轻的 AppKit 验证产品形态；Windows 端先用 Electron 落地以复用同一套 UI 逻辑，后续若要更小体积可迁到 **Tauri 2** 或 **.NET/Avalonia**。

## 文件

```text
Sources/WaitPet/
  main.swift          应用入口
  AppController.swift 应用委托：菜单栏、宠物/卡片面板、热键、定时器、设置窗口
  PetViews.swift      PetPanel / PetView / PetRenderer（矢量小鲸鱼 + 帧条）/ CardView
  PetConfig.swift     pet.json 配置、ConfigStore、十六进制颜色
  CardModel.swift     Entry / Wordbook / Mode / GlossLanguage / WordDeck / TypingState
  Wordbook.swift      词库解析、候选路径、热加载监听、首次运行写入
  Petdex.swift        Petdex manifest / 本地目录 / pet.json 解析、在线安装、九状态网格
  UnreadWatcher.swift 可选的辅助功能未读角标感应（只读窗口标题）
  QuoteWatcher.swift westock 行情适配、交易时段、九状态映射
Resources/            Info.plist、words.json、phrases.json
scripts/build-app.sh  编译 release + 拼 .app + ad-hoc 签名
desktop/              Electron 版：src/（main、preload、petdex、unread、pet.*、card.*、import.*）、assets/、build/（图标）、electron-builder.yml
```
