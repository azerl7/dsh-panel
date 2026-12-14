# dsh 管理面板 — DeepSeek Harness 零窗口后台常驻（Windows）

单文件脚本，丢进工作目录即可。npm 全局安装版（`dsh` 在 PATH 上）。

**全程不需要管理员权限。**

---

## ⚠️ 重要：文件编码

**`dsh-panel.bat` 是 ANSI/GBK 编码（代码页 936），不是 UTF-8。**

这是 cmd 的硬性要求，不是风格偏好：

> cmd.exe 默认用 GBK 读批处理文件。如果文件是 UTF-8，它会按 GBK 硬解，
> 多字节汉字被**拦腰截断**，碎片被当成命令去执行，于是就报
> `'查看状态' is not recognized as an internal or external command`。

本文件已按 GBK + CRLF 落盘，脚本内也写了 `chcp 936`，两边对齐，**不会错位**。

### 你需要做什么

| 场景 | 做法 |
|---|---|
| 只是运行 | **什么都不用做** |
| 想改脚本 | 记事本 → 另存为 → **编码选 ANSI**（别选 UTF-8）|
| VS Code 改 | 右下角编码 → **GBK** → 保存 |
| Notepad++ 改 | 菜单 编码 → **转为 ANSI** |
| 不小心存成 UTF-8 了 | 跑 `dsh-panel.bat doctor`，它会**自动在旁边生成一份 ANSI 副本**给你 |

### 如果你的 Windows 是英文版

`chcp 936` 一样能用，脚本功能完全正常，只是控制台字体可能显示不出汉字
（右键标题栏 → 属性 → 字体 → 选「新宋体」或「微软雅黑」即可）。

---

## 用法

### 交互式菜单（双击直接进）

```
dsh-panel.bat
```

```
 ============================================================
    DeepSeek Harness (dsh)  控制台
 ============================================================
    当前状态 : 运行中 (PID 12345)
    监听端口 : 3080
    工作目录 : D:\work\
    登录自启 : 未开启
 ============================================================

    装  [01] 安装运行环境  Node / pnpm / dsh 一键补齐

    备  [02] 备份          给 DSH_HOME 拍一份快照

    控  [03] 启动          零窗口后台拉起 dsh
        [04] 重启          停掉当前实例再拉起新的
        [05] 停止          结束 dsh，释放端口

    看  [06] 打开 Web UI   取启动地址并在浏览器打开
        [07] 查看状态      端口 / PID / 自启状态
        [08] 查看日志      最后 60 行
        [09] 查看插件      列出 profile 里装了什么
        [10] 查看资源占用  内存 / CPU / 磁盘

    改  [11] 登录自启      开启（用户级，不需要管理员）
        [12] 取消自启
        [13] 更新 dsh      升级前自动备份，可回滚
        [14] 安装插件      按包名装（依赖 pnpm）
        [15] 删除插件      按包名卸载（先备份 profile 配置）

    卸  [16] 卸载 / 清理   卸载本体 / 清数据 / 管备份

    诊  [17] 环境体检      权限 / dsh 路径 / pnpm / MOTW / 端口

        [0] 退出
```

输入编号回车即可（`01` 和 `1` 都认），也可以直接敲英文（`start` / `restart` / `stop` …）。
每个操作执行完会回到菜单，可以连续操作。

### 命令行模式（写脚本 / 快捷方式用）

```cmd
dsh-panel.bat start        :: 启动（阻塞到就绪）
dsh-panel.bat restart      :: 重启
dsh-panel.bat stop         :: 停止
dsh-panel.bat status       :: 状态（退出码 0=在跑 1=没跑）
dsh-panel.bat url          :: 只输出启动地址（机器可读）
dsh-panel.bat pid          :: 只输出进程 PID（机器可读）
dsh-panel.bat wait [秒]    :: 等待就绪，默认 60 秒
dsh-panel.bat usage       :: 查看资源占用（内存 / CPU / 磁盘）
dsh-panel.bat log          :: 日志最后 60 行
dsh-panel.bat autostart    :: 登录自启
dsh-panel.bat noautostart  :: 取消自启
dsh-panel.bat doctor       :: 环境体检（含编码自检）
dsh-panel.bat update [渠道] :: 更新 dsh，渠道 = next(默认) / latest / 具体版本号
dsh-panel.bat plugins      :: 列出已安装插件
dsh-panel.bat remove <包名> :: 卸载插件
dsh-panel.bat install [渠道] :: 补齐运行环境，渠道 = latest(默认) / next / 具体版本号
dsh-panel.bat pluginadd <包名> :: 安装插件
dsh-panel.bat backup     :: 备份 DSH_HOME
dsh-panel.bat uninstall  :: 卸载本体 / 清理数据
dsh-panel.bat selftest     :: 脚本自检（排查闪退 / 定位坏掉的子过程）
dsh-panel.bat debug        :: 诊断模式，逐条回显（不进菜单，配合 cmd /k 用）
```

> 在别的 .bat 里调用本脚本时**必须加 `call`**，否则控制权不返回。
> 完整调用规范、退出码表、实战模板见 **`scripting-guide.md`**。

---

## 关于「需要管理员权限」

这是上一版的老毛病，成因有两个，现在都处理掉了：

### 1. `schtasks` 本身就要管理员

微软文档写得很直白：*「只有系统管理员可以排程工作」*，`schtasks /create` 报
`Access is denied` 是设计如此，不是你机器的问题。

**现在不用 schtasks 了**，改成往**启动文件夹**丢一个 VBS：

```
%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DSH-Panel.vbs
```

这是纯用户级目录，写它不需要任何特权。登录时 Explorer 用 wscript 跑这个
VBS（.vbs 默认就是 wscript 打开，无控制台），VBS 再以 SW_HIDE 拉起 dsh。

> 如果你在「任务管理器 → 启动应用」里看到它被禁用了，重新启用一下。

另一种等价做法是写注册表 `HKCU\...\CurrentVersion\Run`（同样不需要管理员），
需要的话我给你加上。

### 2. 文件的 Mark of the Web

从网上下载的 .bat 会带 `Zone.Identifier` 标记，可能触发
「这些文件可能有害」拦截。菜单里的 **[17] 环境体检** 会检查并**自动解封**
（`Unblock-File` 不需要管理员）。

解封失败的话手动来一次：右键文件 → 属性 → 勾选「解除锁定」→ 确定。

### 3. 万一旧实例是管理员起的

非管理员进程没法结束管理员进程。脚本检测到这种情况会明确提示：

```
[DSH] !! 没能结束 PID 12345，多半是它当初以管理员权限启动的。
       请用管理员身份跑一次本脚本的 stop，之后就再也不用提权了。
```

这种情况用管理员跑**一次** `stop` 即可，之后全程普通用户。

---

## 零窗口是怎么做到的

**不要用 `start /min`** —— 那只是新建一个最小化的 cmd 窗口，你把它关掉 dsh 照样死。

本脚本的做法：

```
dsh-panel.bat  →  生成 %TEMP%\dsh-panel-hidden.vbs
             →  wscript.exe dsh-panel-hidden.vbs
                 └─ CreateObject("WScript.Shell").Run "cmd /c call "<脚本>" __run__", 0, False
                                                                          ↑ 0 = SW_HIDE
             →  wscript 是 GUI 程序，本身没有控制台
             →  dsh 拿到的是属于它自己的隐藏控制台，跟你当前这个 cmd 窗口毫无关系
```

结果：

- 桌面上、任务栏上**不会出现任何 cmd 窗口**
- 关掉你原来的 cmd 窗口 → dsh 继续跑
- 注销 / 断网 / 远程桌面断开 → dsh 继续跑
- 任务管理器里会看到一个 `cmd.exe` 进程（隐藏窗口），那是 dsh 的宿主，不是"窗口"

> 隐藏窗口的 PowerShell 再去拉隐藏子进程，是 Defender `Trojan:Win32/PowhidSubExec.B`
> 的行为特征。这里用 VBS（wscript），不走 PowerShell 那条特征，规避掉了。

---

## restart 做了什么

```
1. taskkill /PID <监听 3080 的进程> /T /F    ← /T 连子进程一起收，不留残余
2. 轮询 netstat，等端口 3080 真正释放         ← 不等会 EADDRINUSE
3. 复查端口，必要时报错并提示换端口
4. 清空旧日志                                 ← 不清会捞到上一轮的过期 token
5. 走跟 start 完全一样的隐藏 VBS 拉起流程
6. 等就绪 → 捞新 token 链接 → 自动开浏览器
```

**重启后浏览器不会掉登录**：dsh 的会话 cookie 绑 host:port、30 天有效，
**dsh 重启不失效**，老标签页刷新一下就能继续用。

---

## token 说明

dsh 0.1.2 起 Web UI 有浏览器鉴权，启动时打印一次性链接：

```
dsh web: http://127.0.0.1:3080/?token=eyJhbGciOi...
```

- 先打开这条**带 token** 的链接，浏览器才拿到签名 cookie
- 之后 30 天内直接开 `http://127.0.0.1:3080` 就能进
- cookie 绑 host:port，**dsh 重启也不失效** → 这个握手一辈子基本只做一次

脚本会自动从日志里把这条链接捞出来并打开浏览器。

dsh 0.1.1 及更早版本没有鉴权，直接开 `http://127.0.0.1:3080` 即可。

---

## 其它

- **工作目录**：脚本在**自己所在目录**下拉起 dsh，把该目录当工作区
- **日志**：`%DSH_HOME%\logs\dsh-panel.log`（DSH_HOME 默认 `%USERPROFILE%\.dsh`；官方 logs/ 目录放的是 dsh 自己的启动失败报告，脚本这份加了前缀区分）
- **改端口**：编辑脚本顶部 `set "PORT=3080"`
- **停止**：`dsh-panel.bat stop`（按端口精确定位，不会误杀你机器上别的 node 进程）

---

## 资源占用

`dsh web` 跑的是**一个 Node 进程**，HTTP/WebSocket 服务 + 全部插件（内置 159 个）都在这个进程里。

| 组件 | 空闲时 | 执行任务时 |
|---|---|---|
| HTTP + WebSocket 服务 | 常驻，CPU ≈ 0 | 同 |
| 插件树 | 常驻内存 | 同 |
| 事件记录 + zstd 压缩写盘 | 无 | **主要 CPU 开销** |
| 工具子进程（bash / ripgrep） | 无 | 随任务起落 |
| **模型推理** | — | **不在你机器上**（云 API），GPU 占用 0 |
| 会话标题生成 | 无 | 每个新会话首次提问时**额外一次 LLM 调用** |

三条结论：

1. **CPU 跟任务走** —— 任务结束立刻回落到接近 0
2. **内存不回落** —— Node 的 GC 不主动把内存还给 OS，跑久了 RSS 缓慢爬升是正常现象
3. **磁盘单调增长** —— 会话日志（zstd）在 `~/.dsh/sessions/`

### 怎么看

```cmd
dsh-panel.bat usage
```

输出：PID / 工作集内存 / 私有内存 / 累计 CPU 秒 / 线程数 / 句柄数 / DSH_HOME 磁盘占用。

### 一个容易忽略的坑：spill 临时文件

工具输出超过 **50KB**（`maxInlineBytes` 默认 50000 UTF-8 字节）会落盘成 session 级临时文件，
而这些文件**没有过期清理策略**（官方原话：*persist until externally cleaned*）。
跑批量任务时这块可能比会话日志还大，得自己清。

### 遥测

官方默认 `FEEDBACK_ONLY` —— 只有你提交 `/feedback` 时才上传会话日志后缀，普通对话**不会持续外发**。

**本脚本默认已经帮你关掉了**（`DSH_TELEMETRY_DISABLED=1`），因为它后台常驻、静默运行。
想改回跟随官方默认，把脚本开头那行改成：

```cmd
set DSH_TELEMETRY_MODE=FEEDBACK_ONLY
```

（`DSH_TELEMETRY_DISABLED` 是最高优先级硬开关，设成任意非空值都算关，需重启 dsh 生效）

注意 `plugin-package-inventory-deepseek` 默认开着，会在每次 DeepSeek API 请求里带上插件包名和版本
——这是请求元数据，不占模型输入 token。

### 谁在吃资源

官方和社区的共识是：**框架本身很轻，大头在你接的 LLM 和装的插件。**

- 装了一堆第三方插件 → 每个都常驻同一个 Node 进程
- 点了本地模型（Ollama / vLLM）→ 那才是吃 GPU 和内存的大头
- 想知道具体是哪个插件在拖后腿 → 社区有 `dsh-perf-lens`（按插件归因 CPU/堆/磁盘）和
  `dsh-vitals`（CPU/内存/GPU 面板）

---

## 代码结构（改脚本前先看这段）

整个脚本按「**一个功能 = 一个标签**」组织，标签大致分四类：

| 区域 | 标签 | 作用 |
|---|---|---|
| 分发 | （文件头部） | 命令行参数 → 功能标签；无参进 `:menu` |
| 交互 | `:menu` `:m_exit` `:m_open` | 菜单显示、选择分发、退出、开浏览器 |
| 功能 | `:start` `:restart` `:stop` `:status` `:url` `:pid` `:wait` `:usage` `:log` `:autostart` `:noautostart` `:doctor` | 一个标签一件事，各自 `goto :after` 收尾 |
| 子过程 | `:get_url` `:norm` `:do_stop` `:wait_port_free` `:port_pid` | 可复用的小逻辑，`goto :eof` 返回 |

### 三个约定

**1. 菜单分发表按菜单显示顺序排**

```
rem ---------- 菜单分发 ----------
rem  顺序 = 菜单显示顺序。每组先数字、后英文别名，一一对应。
rem  新增一项：加一行数字 + 若干别名行，再把菜单里对应那行补上
if /i "%PICK%"=="1"           goto :start
if /i "%PICK%"=="start"       goto :start
...
```

新增一个功能 = 菜单加一行 + 这里加一行数字（和可选别名），位置跟着菜单顺序走。

**2. 输入统一走 `%PICK%`**

`:norm` 子过程把前导零去掉（`01` → `1`），**原地改写 `PICK`**，
所以分发表里只有一个变量，数字和英文别名用同一套比较。

**3. 功能代码不直接退出**

每个功能标签做完自己的事，统一 `goto :after` 收尾：

```bat
:after
if "%INMENU%"=="1" (
    echo.
    echo  -----------------------------------------------
    pause
    goto :menu
)
exit /b %RC%
```

- 菜单模式 → 暂停一下回到菜单
- 命令行模式 → 按 `%RC%` 退出（`0` 成功 / `1` 失败）

新增功能时，**别忘了设 `RC`**（成功 0，失败 1），外部脚本靠它判断成败。

### ⚠️ 改的时候最容易踩的坑

**`%%` 不是变量引用，是转义百分号。**

```bat
set "X=%%PICK%%"    ← 错！得到字面量 "%PICK%"
set "X=%PICK%"      ← 对！拿到 PICK 的值
```

`%%` 只有在 `for` 循环里才是循环变量（`%%i` / `%%u` / `%%p`）。
在循环外用 `%%`，cmd 会把它当成转义，结果就是**变量永远取不到值**。
（这个坑我踩过一次，症状是菜单输入全部失灵。）

**改完记得核对行尾**：文件必须是 **ANSI/GBK 编码 + CRLF 换行**，
用编辑器另存为时别选 UTF-8，也别让它存成 LF。

---

## 更新 dsh（菜单 [13]）

```cmd
dsh-panel.bat update              :: 交互选渠道，默认 latest
dsh-panel.bat update next         :: 装 next 标签指向的版本
dsh-panel.bat update latest       :: 装稳定线
dsh-panel.bat update 0.2.2-rc.5   :: 钉死某个版本
```

### 选渠道时能看到每个版本号

脚本会现查 npm 上的 dist-tags，把每个渠道的**具体版本号**列出来，
并标出它和当前版本的关系：

```
       可选渠道:
         [1] latest  0.2.2-rc.5     稳定线         <-- 与当前相同
         [2] next    0.2.2-rc.5     预发布通道     <-- 与当前相同
         [3] alpha   0.2.3-alpha.3  更新的预发布   <-- 有新版本
         [4] 手动输入具体版本号

     请输入序号（直接回车 = 1）:
```

关系标记一共四种：

| 标记 | 含义 |
|---|---|
| `<-- 与当前相同` | 装这个等于没变化 |
| `<-- 有新版本` | 装这个会升级 |
| `<-- 比当前旧` | 装这个会降级 |
| `<-- 同主版本，预发布不同` | 主版本号一样、预发布标识不同，脚本**不硬判**大小 |

最后一种是**有意保守**：预发布标识符按 semver 规则是「数字按数值比、字符串按字典序比」，
`rc.9` 和 `rc.10` 这种跨位数的在 cmd 里极易判反，所以只报「不同」，不替你下结论。

> 实现上调 `node -e` 做比较，不依赖额外包 —— 能跑 dsh 就一定装过 node。

#### 查不到版本号时照样能更新

版本信息是从 npm 现查的，网络不通就查不到。这时候**不会卡住**：

- 选 [1]/[2]/[3] 时会自动**回退成标签名**（`latest` / `next` / `alpha`），
  而 `npm install -g @deepseek-ai/dsh@latest` 对 npm 是合法目标 —— **npm 自己会去解析这个标签**
- 也可以选 [4] 直接手写版本号
- 命令行更省事：`dsh-panel.bat update latest` / `dsh-panel.bat update alpha`

版本号本身用 `npm dist-tag ls` 读（纯文本，一行一个「标签: 版本号」），
不解析 JSON —— 免得 npm 多打一行什么提示就把整个解析搞挂。

### ⚠️ 两个必须知道的坑

**1. `latest` 不一定是最新的，要看 npm 上的 dist-tags**

npm 的 `latest` / `next` / `alpha` 是官方自己维护的标签，指向哪个版本**会变**，
没有「latest 故意落后于 next」这种固定规律。实测（2026-12-02）：
`latest = 0.2.2-rc.5` / `next = 0.2.2-rc.5`（两者相同）/ `alpha = 0.2.3-alpha.3`。

脚本**不写死任何标签**，每次现查 npm 上真实的 dist-tags 并全列出来给你选，
提示语里会告诉你「直接回车用 latest / 填 alpha 装更新的预发布」。

**2. 跨版本会改写会话日志格式**

dsh 是开发者预览版，跨版本会把会话日志升级到新格式（如 V3），**而新格式无法被旧版读回**。
官方原话就是 *「Back up $DSH_HOME before the first run」*。

所以脚本的更新流程是：

```
1/6  读当前版本、Node 版本、两个 dist-tag
2/6  选渠道（next / latest / 具体版本号）
3/6  备份  $DSH_HOME  →  ~/.dsh-backup-<时间戳>/
4/6  停掉运行中的实例
5/6  npm install -g @deepseek-ai/dsh@<渠道>
     清理 npm 缓存（pnpm 则 pnpm store prune）
6/6  版本对比 + 打印回滚命令 + 重新启动
```

**备份失败会直接中止更新**，不会带着风险往下走。

### 回滚

更新完会打印旧版本号，回滚就一条命令：

```cmd
npm install -g @deepseek-ai/dsh@0.2.2-rc.5
```

如果回滚后老会话读不了（格式已经被改成 V3），从备份目录恢复：

```cmd
robocopy "%USERPROFILE%\.dsh-backup-20261027-153000\dsh" "%DSH_HOME%" /E /R:1 /W:1
```

### 洁癖清理

| 操作 | 是否自动 | 说明 |
|---|---|---|
| 备份 `$DSH_HOME`（含会话日志） | ✅ 自动 | robocopy，排除 `cache` 目录 |
| 备份 `settings.yaml` / `.credentials.yaml` / `.env` | ✅ 自动 | 小文件，单独再拷一份到备份根目录 |
| `npm cache clean --force` | ✅ 自动 | 回收下载缓存（pnpm 则 `pnpm store prune`）|
| 删 `~/.dsh/profiles\web\node_modules` | ❌ 手动 | 会强制重装插件，按需再删 |
| 删 `~/.dsh/sessions` | ❌ **不建议** | 那是你的会话历史，删了就没了 |

### 其它

- **更新本体 ≠ 更新插件**。插件走 `dsh plugin`（pnpm）另一条通道，本次没动，
  更新完到 Web UI 的插件页看「可更新」徽标。
- **Node 版本**：**不写死**。以 npm 上发布包 `engines.node` 字段为准（实测当前是 `>=24.9.0`），官方随时会改。
  脚本现查该字段显示给你看，并在安装时加 `--engine-strict`，由 npm 用官方 semver 判定，
  不达标直接拒绝安装 —— 不会像以前那样放行一个根本跑不起来的 Node 版本。
- **换 Node 版本后版本会「变回去」**：全局目录跟着 Node 走，用 nvm 切过之后
  `dsh --version` 可能看到另一份安装。

---

## 排障：更新时卡在某一步

### 卡在「1/6 读取版本信息」

这是老版本的 bug，已修。原因是 **npm 装出来的 `dsh` 其实是个 `dsh.cmd`（批处理文件）**，
而 cmd 有条铁律：

> 在 .bat 里调用另一个 .bat **必须加 `call`**，否则**父脚本会被直接丢弃**。
> （微软文档原话：*you must use the `call` command, otherwise the first batch file is terminated*）

老版本写的是：

```bat
"%DSH_CMD%" --version > "%TEMP%\dsh-ver.txt" 2>nul      ← 少了 call
```

于是脚本在这一行被终止，输出永远停在「读取版本信息 ...」，后面的「当前版本」打不出来。

**现在的做法**：根本不执行 dsh，直接读它自己的 `package.json` 取版本号——

```
<dsh.cmd 所在目录>\node_modules\@deepseek-ai\dsh\package.json  →  "version" 字段
```

秒回、不联网、不可能卡，而且不依赖 `--version` 在任何版本上的行为。

### 通用规则（本脚本里也遵守）

| 情况 | 写法 |
|---|---|
| 在 .bat 里调另一个 .bat / .cmd | **必须 `call`**：`call npm install -g xxx` |
| 在 .bat 里调 .exe | 不用 call：`node --version`、`robocopy`、`taskkill` |
| 在 `for /f` 里调命令 | 不用 call（for /f 自己起子 cmd）：`for /f %%i in ('npm root -g') do ...` |

> 本脚本里 `:run` 段（真正启动 dsh 的地方）**故意不加 `call`** ——
> 那里就是要让控制权交给 dsh.cmd，让那个隐藏窗口当服务的宿主，dsh 退出时它也跟着走。

### 网络相关的卡顿

更新流程里凡是走网络的步骤都加了超时保护：

```cmd
npm view @deepseek-ai/dsh dist-tags --json --fetch-timeout=20000 --fetch-retries=0
```

如果 `dist-tags` 查不到（网络不通），脚本会提示「没查到 dist-tags，可直接手写版本号」，
你也可以手动指定：

```cmd
dsh-panel.bat update 0.2.2-rc.5
```

换源重来：

```cmd
npm config set registry https://registry.npmjs.org
```

### 只想看版本不想更新

```cmd
dsh-panel.bat doctor
```

里面会打印 dsh 路径、版本、Node 版本、端口占用、自启状态、文件编码。

---

## 插件管理

### 插件装在哪

dsh 的插件不是全局的，而是**按 profile 装**的：

```
$DSH_HOME/profiles/<profile>/          ← 默认 ~/.dsh/profiles/web
├── package.json                        ← dependencies（额外插件）+ dsh.profile.bundles（组合层）
├── pnpm-lock.yaml
├── pnpm-workspace.yaml                 ← Git 源插件的构建放行策略 allowBuilds 在这
├── cordis.patch.yml                    ← 你自己的覆盖层，dsh 不管
└── node_modules/
```

所以 `dsh plugin --profile web add/remove` 只影响 `web` 这个 profile，
别的 profile 里的同一个插件不受影响。

### [09] 查看插件

直接读 profile 的 `package.json`，分两段显示：

```
  [组合层 bundles]
      @deepseek-ai/dsh-base
      @deepseek-ai/dsh-panel-app
      dshmarket

  [额外插件 dependencies · 可用 remove 卸载]
      dsh-vitals   0.1.0
      @jeremy9682/dsh-skill-pack   0.2.0
```

> `bundles` 是组合层，`dependencies` 才是你额外装的插件。
> **内置的 `@deepseek-ai/dsh-base` / `dsh-panel-app` / `dsh-headless` 来自 dsh 安装本体，不是 pnpm 管的，别删。**

### [15] 删除插件

```cmd
dsh-panel.bat remove dsh-vitals
dsh-panel.bat remove @jeremy9682/dsh-skill-pack
```

流程：

```
1. 让你确认包名（包名写错 pnpm 会报错，别凭记忆敲）
2. 备份 profile 配置到 ~/.dsh-backup-plugins-<时间戳>/
     package.json / pnpm-lock.yaml / pnpm-workspace.yaml / cordis.patch.yml
3. 如果 dsh 正在跑，先停掉（官方建议：别在插件加载中删文件）
4. dsh plugin --profile web remove <包名>
5. 检查 cordis.patch.yml 里还有没有残留，提醒手动清
6. 提示重启 dsh web 才生效，并问你要不要现在重启
```

### ⚠️ 最容易漏的一步：cordis.patch.yml

`dsh plugin remove` 会清掉**两处**：pnpm 依赖 + `dsh.profile.bundles` 里的层。

但 **`cordis.patch.yml` 是你自己的覆盖层，pnpm 不认识它，dsh 也不会替你清**。
里面如果留着那个插件的配置行，下次启动会指向一个已经不存在的包而报错。

脚本会自动检测并提醒你，手动删掉那一段即可。

### 其它要点

- **重启才生效**：dsh 在 profile 启动时就定下了 bundle 集合，运行中的进程还留着旧的
- **别手删 node_modules 里的插件目录**：文件没了但 manifest 还在，profile 仍会解析到一个不存在的包
- **查依赖关系**：`dsh plugin --profile web why <包名>`
- **看组合后的配置树**：`dsh --profile web --dump-config`，确认那个插件的层还在不在
- **装 Git 源插件会被 pnpm 拦**（构建脚本）：报 `ERR_PNPM_GIT_DEPEND_PREPARE_NOT_ALLOWED` 时，
  dsh 会打印出要把哪个键加进 `pnpm-workspace.yaml` 的 `allowBuilds`，加完重跑一次
---

## 一键安装 dsh（菜单 [01]）

    dsh-panel.bat install            :: 交互选渠道，默认 latest（稳定线）
    dsh-panel.bat install next       :: 装最新
    dsh-panel.bat install 0.2.2-rc.5 :: 钉死某个版本

### 流程

    1. 查 Node 版本 —— 要求以 npm 上发布包的 engines 字段为准，现查现显示
       （拆成 主版本.次版本 做纯批处理数值比较，不依赖 node -p 里的 && / ||）
    2. 查 npm：没有就直接告诉你去装完整版 Node
    3. 打印 npm 源 + 全局目录
       全局目录在 Program Files 下 -> 提示改到用户目录，装完就不用提权
    4. 查 dist-tags，把 latest / next 两个版本都列出来让你选
    5. 已经装过就提醒一句「继续会覆盖安装」
    6. npm install -g @deepseek-ai/dsh@<渠道>
    7. 装完重新定位一次 dsh（本进程启动时它还没装）
    8. 读 package.json 验证版本
    9. 清理 npm 缓存
   10. 问你要不要现在直接启动

### 几个要点

- **首次安装默认走 `latest`（稳定线）**，跟更新流程默认 `next` 不同：
  第一次装求稳，已经跑起来了才追新。菜单里两个都会把实际版本号列出来，
  想换渠道直接输入即可。
- **不需要管理员权限**：npm 在 Windows 上的全局目录默认是 `%APPDATA%\npm`（用户级）。
  脚本会检查 `npm config get prefix`，如果发现落在 `Program Files` 下，
  会提示你改到用户目录：

      npm config set prefix "%APPDATA%\npm"

  改完重开一个 cmd 窗口即可。
- **装完可能 PATH 还没生效**（当前这个 cmd 是装之前开的），
  脚本会检测并提示「新开一个 cmd 窗口再试」。
- **标签要现查**：npm 的 `latest` / `next` / `alpha` 指向会变，脚本每次现查并全列出来。
  想要更新的预发布版本，填 `alpha`。
- **Node 版本不达标会被 npm 拦下来**：安装时带 `--engine-strict`，
  npm 按官方 `engines` 判定，不满足直接拒绝安装。脚本只做「明显太老」的预检。
- **装 dsh 的流程放在子过程 `:do_install_dsh` 里**（2026-11-26 修复）：
  以前是从括号块内部 `goto` 出去跳到 `:up_ask_channel` / `:up_done`，
  一旦中途出错，流程就可能从括号块里走丢 —— 表现就是「窗口直接关掉」。
  现在改成子过程 + `exit /b` 返回码，上层**必定**能走到「7. 收尾」，
  不会因为中间任何一步失败而把脚本带出界。
- **渠道选择修好了**（2026-11-26 修复）：以前 `set "UPCH=%~2"` 在菜单模式下
  会把 UPCH 设成「已定义但为空」，导致 `if not defined UPCH` 判定为真，
  **既不弹渠道提示、也不套用默认的 latest**，直接去装空版本的包。
  现在先清空、再按需赋值，判断一律用 `if "!UPCH!"==""`。
---

---

## 备份（菜单 [02]）

给 `$DSH_HOME` 拍一份快照，产物落在**官方 backup 类别** `$DSH_HOME/backup/<时间戳>/`。

```cmd
    dsh-panel.bat backup            :: 交互选范围
```

三个范围：

| 选项 | 备份什么 | 说明 |
|---|---|---|
| 1 | 整个 `$DSH_HOME` | 推荐。排除 `cache/` 和 `backup/`（不套娃） |
| 2 | 配置 + 凭据 | 最小最快，几 KB |
| 3 | 配置 + 凭据 + 会话历史 | 会话最占地方 |

每次备份都会写一份 `备份说明.txt`（时间、DSH_HOME、范围），并打印**统一回滚命令**：

```cmd
robocopy "<备份目录>" "%DSH_HOME%" /E /R:1 /W:1
```

不带 `/MIR` —— 只覆盖不删多余，回滚时不会误删新文件。

更新 dsh、删除插件、卸载清理这三条路径都复用同一套备份子过程，产物格式一致。

---

## 卸载 / 清理（菜单 [16]）

```cmd
    dsh-panel.bat uninstall
```

进入后有两个入口：

| 选项 | 做什么 |
|---|---|
| **[1] 卸载 dsh 本体 / 清理数据** | 走完整的三步向导（下面详述） |
| **[2] 只管理历史备份** | **只查看 / 逐个删除历史备份，不用卸载任何东西** |

> 只想清几个旧备份、又不想动 dsh 本体时，用 **[2]** 就行。

### 三步向导

每项三个状态，输入编号循环切换：

| 状态 | 含义 |
|---|---|
| **保留** | 不动它 |
| **备份后删** | 先备份再删（从「保留」切过来第一次就是它） |
| **直接删** | 不备份直接删 |

十项：

```
  1. dsh 本体         卸载全局包 @deepseek-ai/dsh + dsh 命令
  2. 配置层           .env / cordis.patch.yml / AGENTS.md / skills
  3. 登录凭据         .credentials.yaml / settings.yaml
  4. 会话历史         sessions
  5. profile          profiles  含已装插件
  6. 其它数据         storages / attachments / dsh-runtimes / liveshare
  7. 状态与日志       logs / .anonymous-user-id / llm-deepseek / office-kit
  8. 缓存             cache / speech-to-text
  9. 登录自启         启动文件夹里的 DSH-Panel.vbs
 10. 脚本临时文件     %TEMP%\dsh-panel-hidden.vbs
```

- **默认只清 1、9、10**（本体 + 自启 + 临时文件），其余保留 —— 也就是「只卸程序，数据留着」
- 第 1 项本体只有两态（保留 / 直接删），备份全局包没意义
- **第 1 项选「保留」就等于「只清数据不卸本体」**
- **删本体时强制连带取消登录自启** —— 本体没了自启留着只会天天报错

### 历史备份管理

第 2 步会列出**所有**历史备份，逐个勾选（也可以从入口的 **[2]** 直接进来）：

- `$DSH_HOME/backup/*`（官方位置）
- `%USERPROFILE%/.dsh-backup-*`（旧版本留下的）
- `%USERPROFILE%/.dsh-archive/*`（卸载时搬过来的）

**勾选 = 删掉它，不勾 = 保留**（默认全保留）。

### 执行顺序

1. 停掉运行中的实例（不然文件被占着删不掉）
2. 备份标记为「备份后删」的项
3. 把 `$DSH_HOME/backup/` **整体搬到** `%USERPROFILE%/.dsh-archive/` —— 这样卸载完备份还在
4. 删除勾选的历史备份
5. 删除各项数据
6. 卸载本体（`npm uninstall -g` / `pnpm remove -g`）
7. 取消登录自启
8. 清 npm 缓存

**不碰的东西**：`~/.agents`（跟别的 agent 工具共享）、Node.js / npm / pnpm 本体。
**不自动跑** `pnpm store prune` —— 它会清掉整个 pnpm store，可能影响别的项目，脚本只在提示里说一句。

---

## 菜单排序规则（新增选项按这个来）

菜单按**「用户动机的自然顺序」**分七段，段内先主流程后辅助：

| 段 | 含义 | 现有选项 |
|---|---|---|
| **装** | 一次性前置动作 | 安装 dsh |
| **备** | 保命快照 | 备份 |
| **控** | 进程生命周期 | 启动 → 重启 → 停止 |
| **看** | 只读观察 | 打开 Web UI → 查看状态 → 查看日志 → 查看插件 → 查看资源占用 |
| **改** | 会改配置或装卸 | 登录自启 → 取消自启 → 更新 dsh → 安装插件 → 删除插件 |
| **卸** | 不可逆的终态操作 | 卸载 / 清理 |
| **诊** | 排障 | 环境体检 |
| **退** | 退出 | 退出 |

### 增删功能要做四件事

1. **把全部功能重新过一遍**，逐个判断归属段 —— 是只读的看？是改东西的？
   是排障？还是不可逆的终态操作？**不要就地插一个**，
   因为插在中间会让后面所有功能的编号全体顺延。
2. **按新归属重排整个菜单**，编号顺延（两位补零）。
   比如加一个「备份」，它既不是装环境也不是改配置，而是「保命快照」，
   就独立成「备」段放在「装」后面 —— 后面的控/看/改/诊全部往后挪。
3. **同步改三处**，少一处就会出现「菜单显示 A、实际执行 B」：
   - 菜单显示那段 `echo`
   - 分发表 `if /i "%PICK%"==... goto :xxx`
   - 本文件里各功能段（`:xxx` 标签）的先后位置
4. **文档里的菜单编号一起改** —— 本文件、调用指南、脚本内的提示语
   （比如「看日志：选菜单 [8]」），否则会指错地方。

脚本里的分发表上面已经把这套规则写成注释了，改的时候对着看就行。

> 注：命令行子命令名（`start` / `restart` / `install` …）跟菜单编号无关，
> 编号变了但子命令名不变，所以以前敲过的命令照常能用。
---

## pnpm —— 插件通道的硬依赖

dsh **不捆绑 pnpm**。插件命令（`add` / `remove` / `update`）会把参数
原样转发给 profile 目录里的 `pnpm`，所以 pnpm 不在 PATH 上，插件操作
必然失败：

    'pnpm' 不是内部或外部命令，也不是可运行的程序或批处理文件。
    Command failed with exit code 1: pnpm add dshmarket

### 怎么装

    npm install -g pnpm

装完**要新开一个 cmd 窗口**，PATH 才生效。

如果上面报权限错误（npm 全局目录在 `Program Files` 下），二选一：

    A. 用管理员身份跑一次:  npm install -g pnpm
    B. 用 corepack:           corepack enable pnpm

> ⚠️ **Node 25+ 已经不再自带 corepack**（Node 24 及之前才有）。
> 用 B 的话要先 `npm install -g corepack`。

### 脚本里已经处理好了

- **菜单 [01] 安装运行环境**：Node / pnpm / dsh 缺什么补什么，pnpm 缺失会自动装
- **菜单 [14] 安装插件 / [15] 删除插件**：动手前先查 pnpm，缺了直接告诉你怎么装
- **菜单 [17] 环境体检**：显示 pnpm 版本，没装会标红

### 装插件时可能遇到的另一个坑

GitHub 源的插件要跑构建脚本，pnpm 默认会拦，报
`ERR_PNPM_GIT_DEPEND_PREPARE_NOT_ALLOWED` 之类。
dsh 会打印出需要把哪个键加到该 profile 的 `pnpm-workspace.yaml` 的
`allowBuilds` 里 —— 加完重跑一次即可。

放行构建本身就是一次信任判断：只装可信来源，尽量锁定 commit
（`github:owner/repo#sha`）。
---

---

## dsh 装在哪 —— 全自动探测，你不用配任何东西

脚本会自己把 dsh 找出来，**使用者不需要填路径、不需要改环境变量**。

### 探测顺序（谁先存在用谁）

| 顺序 | 探测位置 | 覆盖的场景 |
|---|---|---|
| 1 | `where dsh` 取 PATH 里的 `dsh.cmd` | 最常见：装完就在 PATH 里 |
| 2 | `npm prefix -g` → `<prefix>\dsh.cmd` | **自定义了 `npm config set prefix`** |
| 3 | `npm root -g` 反推上一级 | npm 全局目录布局变体 |
| 4 | `pnpm bin -g` → `<bin>\dsh.cmd` | **pnpm 装的**（`pnpm add -g`） |
| 5 | `pnpm root -g` 反推三级 | pnpm 的 `global\5\node_modules` 布局 |
| 6 | `%APPDATA%\npm\ / %LOCALAPPDATA%\pnpm\ / %ProgramFiles%\nodejs` | 装了但没进 PATH |

命中哪一条会记在 `DSH_WHERE` 里，**菜单 [17] 环境体检** 和
`dsh-panel.bat selftest` 都会把「dsh 路径 / 路径来源 / 包管理器」打出来。

### 版本号怎么读

不执行 dsh（dsh.cmd 是 .bat，不加 `call` 调用会丢掉父脚本），直接读它的
`package.json`，依次探测：

1. `dsh.cmd` 同级的 `node_modules` —— npm 全局安装的标准布局
2. `npm root -g`
3. `pnpm root -g`
4. `dsh.cmd` 上一级 / 上两级的 `node_modules`

**一个都找不到时不会静默留空**，界面会明说「版本号读不到」，并且**不会打印空的回滚命令**。

### DSH_HOME（数据目录）

dsh 的数据目录默认是 `%USERPROFILE%\.dsh`。如果你把它改到了别处，设一个
`DSH_HOME` 环境变量即可，脚本里**所有**跟 dsh 数据有关的路径都会跟着走：

- 日志目录 `%DSH_HOME%\logs`
- profile 目录 `%DSH_HOME%\profiles\web`
- **更新前的备份**（以前写死 `%USERPROFILE%\.dsh`，DSH_HOME 一改就备错目录）
- 资源占用里的磁盘统计

### ⚠️ 改脚本时的两个地雷

| 地雷 | 说明 |
|---|---|
| **rem 注释里别写半角括号** | `rem    1) xxx` 里的 `)` 有被 cmd 当成块结束符的风险，写注释一律用 `.` 或全角 `）` |
| **括号块里的 set /p 提示符别带半角括号** | 同上，提示符里的 `()` 会截断块。脚本内已全部改成全角 |

## 脚本「闪退 / 直接退出」怎么查

批处理一旦在 cmd 的**解析阶段**出错，整个脚本会被直接丢弃 —— 窗口「一闪而过」，
错误信息跟着一起消失。三个办法把它留住 / 定位：

### 办法一（首选）：用 `cmd /k` 跑，窗口不关

    cmd /k dsh-panel.bat

`/k` = 执行完命令**保持窗口不关**。脚本中途挂掉时窗口会停在那一屏，
把**最后 20 行**复制回来，就能定位到出错的那一条命令。

命令行模式同理：

    cmd /k dsh-panel.bat install

### 办法二：诊断模式，逐条回显

    cmd /k dsh-panel.bat debug

效果：

- **真正打开了 `echo on`** —— 每条命令执行前都会先打印出来
- 不清屏（不会被 `cls` 抹掉）
- 菜单交互照常
- **看最后停在哪一条命令上，那一条就是出错点**

> 旧版本里 `debug` 只做了「不清屏」、并没有开 `echo on`，等于白跑；
> 现在已经修好。配合 `cmd /k` 用，脚本挂了窗口也不会关。

### 办法三：脚本自检

    dsh-panel.bat selftest

会依次跑一遍脚本内部的关键子过程并打印结果：

| # | 检查项 | 异常意味着 |
|---|---|---|
| 1 | 定位 dsh | dsh 没装 / 不在 PATH（不影响其它功能） |
| 2 | 读 dsh 版本号 | 读的是 `package.json`，读不到只是版本相关功能失效 |
| 3 | 端口探测 | netstat 不可用（老系统或被安全软件拦） |
| 4 | 菜单输入归一化 | 菜单分发逻辑异常 |
| 5 | 查 npm dist-tags | 网络不通（不影响已装好的 dsh） |

自检全过、菜单却仍闪退 → 一定是菜单分发或某个功能段里的**解析问题**，
用办法一 / 办法二抓现场。

### 常见的三个坑

| 现象 | 原因 |
|---|---|
| 报 `'xxx' 不是内部或外部命令` | 文件被存成 UTF-8 了。cmd 用 GBK 硬解 UTF-8，多字节被截断成命令。运行 `dsh-panel.bat doctor` 会自动生成 ANSI 副本 |
| 菜单里输入编号没反应 | 菜单提示里有半角括号 `()`，在括号块里会被 cmd 当成块结束符。脚本内部已全部改成全角 （） |
| 窗口一闪而过 | 用 `cmd /k` 或 `debug` 模式看真实报错 |

---

---

## 官方基准速查（改脚本前先对一遍）

脚本里的每个行为都应该能在官方文档里找到依据。基准来源：

| 文档 | 管什么 |
|---|---|
| `docs/cli-help.zh.md` | 官方 CLI 帮助（命令、参数、示例） |
| `apps/cli/reference/README.zh.md` | profile 启动与插件管理的行为参考 |
| `packages/util/home-paths/README.zh.md` | `$DSH_HOME` 路径解析与五类划分 |
| `docs/user/guide/` | 面向用户的使用指南（工作区、配置、卸载清理） |
| npm registry 的 `@deepseek-ai/dsh` | `engines` 与 `dist-tags` 的唯一事实来源 |

| 事项 | 官方怎么说 | 脚本怎么做的 |
|---|---|---|
| Node 版本要求 | 发布包的 `engines.node`（实测 `>=24.9.0`） | **不写死**，现查 npm 显示；安装时带 `--engine-strict` 由 npm 按官方 semver 判定 |
| 版本渠道 | npm `dist-tags`（latest / next / alpha…），指向随官方发布变 | **不写死任何标签**，每次现查并全列出来 |
| profile 启动 | `dsh web` ≡ `dsh --profile web` | 用 `dsh web --no-open --port N` |
| 插件管理 | `dsh plugin --profile <name> <pnpm-args>` | 完全一致 |
| 官方配置树 | bundles → profile `cordis.patch.yml` → **home 级** `$DSH_HOME/cordis.patch.yml` → `--patch` | 插件列表读 profile manifest，并附 `--dump-config` 权威视图 |
| 启动地址 | 启动打印 `dsh web:` 行，根 URL 带进程 token | 优先精确匹配该行，匹配不到再退回扫 `token=` |
| 工作区 | dsh 把启动目录当默认文件系统位置；**全新 Web UI 必须手动选工作区**，否则会话框不可用 | 启动后提示去 Web UI 选工作区 |
| 内置包 | `@deepseek-ai/dsh-base` / `dsh-panel-app` 等属框架本体 | 提示别删 |
| 配置热重载 | 未启用 HMR 时改配置要重启 | 提示插件改动后需重启 |
| 遥测 | `DSH_TELEMETRY_MODE` 未设 → `FEEDBACK_ONLY`；`DSH_TELEMETRY_DISABLED` 是硬开关 | 默认已关，脚本开头一行可改回 |
| `$DSH_HOME` 划分 | `config` / `data` / `state` / `cache` / `backup` 五类 | 所有路径统一从 `%DSH_HOME%` 推 |
| 备份位置 | 官方 `backup` 类别 = `$DSH_HOME/backup/` | 待卸载 / 备份功能落地时对齐 |
| profile 重置 | `dsh <name> --from-default-profile <template>` | 待卸载功能落地时对齐 |
| 共享目录 | `~/.agents` 跟别的 agent 工具共享，**不能删** | 卸载清单明确排除 |

### 官方卸载清理（Windows）

官方自己的清理脚本只删三处：`%USERPROFILE%\.dsh`、`%APPDATA%\@deepseek-ai\dsh-desktop`、
`%LOCALAPPDATA%\@deepseek-aidsh-desktop-updater`。后两个是**桌面端**的，CLI 版一般没有。

官方还特意提醒：**配了 `DSH_HOME` 的话要自己另外检查，脚本仍会删默认的 `~/.dsh`** ——
本脚本所有路径都从 `%DSH_HOME%` 推，比官方脚本更严谨。
