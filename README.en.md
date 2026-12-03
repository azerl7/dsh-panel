<div align="center">
·
# dsh-panel.bat

**The Windows management panel for DeepSeek Harness (dsh) — zero-window, auto-start, fully-managed background service**

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4?logo=windows)](https://learn.microsoft.com/windows)
[![Shell: Batch](https://img.shields.io/badge/script-Batch-informational.svg)](dsh-panel.bat)

[中文说明](README.md) · [Quick start](#quick-start) · [Menu](#menu) · [Encoding](#️-important-file-encoding)

</div>

---

## What is this

[DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (`dsh`) is DeepSeek's open-source agent harness.
The officially recommended way to run it is `npx @deepseek-ai/dsh web` — but that keeps a **foreground cmd window** open,
gives you no auto-start, and no way to check status, read logs, or manage plugins.

`dsh-panel.bat` wraps all of that into one batch file:

| What you want | How the script does it |
|---|---|
| Run it in the background, no window | Launches through `wscript` + a generated VBS with `SW_HIDE` — **no cmd window on the desktop or taskbar** |
| Start it at login | Drops a VBS into the Startup folder — **user-level, no administrator required** |
| Know whether it is running | Menu `[07] 查看状态` — finds the PID by port, so it never kills an unrelated node process |
| See what it has been doing | Menu `[08] 查看日志` — last 60 lines |
| Which plugins are installed | Menu `[09] 查看插件` — plus the official `--dump-config` tree |
| How much it costs | Menu `[10] 查看资源占用` — memory / CPU / disk |
| Upgrade without regret | Menu `[13] 更新 dsh` — **backs up first** and prints a rollback command |
| Clean everything up | Menu `[16] 卸载 / 清理` — per-item three-state selection, confirmation before deleting |

**Design goal**: the target user is **someone who is not comfortable with the command line**.

- Every path is **auto-detected**; you never have to fill anything in
- Every destructive action (update / remove plugin / uninstall) **backs up first, then asks**
- **No administrator rights** are ever needed
- All paths derive from `DSH_HOME`, so changing it never backs up the wrong directory

## Quick start

### 1. Install the runtime

Installs Node.js, pnpm and dsh in one go (anything already present is skipped):

```cmd
dsh-panel.bat install
```

### 2. Start it

```cmd
dsh-panel.bat start
```

**No cmd window appears.** The script returns only once the service is really ready.

### 3. Open the Web UI

```cmd
dsh-panel.bat url
```

Prints a one-time token URL — paste it into your browser.

### 4. Start at login (optional)

```cmd
dsh-panel.bat autostart
```

### Or use the interactive menu

```cmd
dsh-panel.bat
```

## Menu

Seven groups, 17 items, ordered by natural user intent:

```
装  [01] 安装运行环境  Install Node / pnpm / dsh
备  [02] 备份          Back up DSH_HOME
控  [03] 启动  [04] 重启  [05] 停止
看  [06] 打开 Web UI  [07] 查看状态  [08] 查看日志  [09] 查看插件  [10] 查看资源占用
改  [11] 登录自启  [12] 取消自启  [13] 更新 dsh  [14] 安装插件  [15] 删除插件
卸  [16] 卸载 / 清理   Uninstall / clean up
诊  [17] 环境体检      Environment check
    [0] 退出
```

## Command line

```cmd
dsh-panel.bat install [channel]   :: install the runtime
dsh-panel.bat backup             :: back up DSH_HOME
dsh-panel.bat start              :: start (blocks until ready)
dsh-panel.bat restart            :: restart
dsh-panel.bat stop               :: stop
dsh-panel.bat url                :: print the start URL only (machine-readable)
dsh-panel.bat pid                :: print the PID only (machine-readable)
dsh-panel.bat wait [seconds]     :: wait until ready (default 60)
dsh-panel.bat status             :: 0 = running, 1 = not running
dsh-panel.bat log                :: last 60 log lines
dsh-panel.bat plugins            :: list installed plugins
dsh-panel.bat usage              :: resource usage
dsh-panel.bat autostart          :: enable start-at-login
dsh-panel.bat noautostart        :: disable start-at-login
dsh-panel.bat update [channel]   :: update dsh (backs up first)
dsh-panel.bat pluginadd <pkg>    :: install a plugin
dsh-panel.bat remove <pkg>       :: uninstall a plugin
dsh-panel.bat uninstall          :: uninstall dsh / clean data / manage backups
dsh-panel.bat doctor             :: environment check (encoding + paths)
dsh-panel.bat selftest           :: script self-test
dsh-panel.bat debug              :: diagnostic mode, echoes every command
```

Exit codes: **0 = target state reached, 1 = failure**.
When calling from another batch file, **always prefix with `call`**.

## ⚠️ Important: file encoding and line endings

**`dsh-panel.bat` must be ANSI/GBK (code page 936) **and** use CRLF line endings.**

Chinese text looking like mojibake **on the GitHub web page is normal** — the repo stores the raw GBK bytes, and the
downloaded file is correct.

If double-clicking the downloaded file gives you `'xxx' is not recognized as an internal or external command`,
something converted it to UTF-8 along the way:

- Re-save it with Notepad as **ANSI**, or
- Run `dsh-panel.bat doctor` — it automatically generates a `dsh-panel-ansi.bat` copy for you

## Compatibility

| Item | Requirement |
|---|---|
| OS | Windows 10 / 11 |
| Node.js | Taken from the published package's `engines` field — the script queries it live and installs with `--engine-strict` |
| pnpm | Hard dependency of the dsh plugin channel; the script can install it |
| Privileges | **No administrator rights required** |

## Data locations

| Thing | Where |
|---|---|
| All dsh data | `%DSH_HOME%`, default `%USERPROFILE%\.dsh` |
| Script log | `%DSH_HOME%\logs\dsh-panel.log` |
| Backups | `%DSH_HOME%\backup\<timestamp>\`; moved to `%USERPROFILE%\.dsh-archive\` on uninstall |
| Start-at-login | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DSH-Panel.vbs` |

## Safety

- The script **deletes files** (`[16] 卸载 / 清理`), so it always backs up, always confirms, and always shows you
  an itemised list to tick.
- It will **never touch** `~/.agents` (shared with other agent tools), Node.js, npm or pnpm.
- It will **not** run `pnpm store prune` automatically — that wipes the whole store and may affect your other projects.
- **Telemetry is disabled by default** (upstream default is `FEEDBACK_ONLY`, which uploads only when you submit feedback).
- Uninstalling **does not delete `dsh-panel.bat` itself** — you would not be able to install it again.

## Docs

- [Full manual (Chinese)](docs/usage.md)
- [Scripting guide (Chinese)](docs/scripting-guide.md)
- [DeepSeek Harness official docs](https://deepseek-ai.github.io/deepseek-harness/)

## Credits

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) — the host of this script, MIT licensed
- [Node.js](https://nodejs.org/) / [pnpm](https://pnpm.io/) / [npm](https://www.npmjs.com/)

## Disclaimer

This is a **third-party** tool and is **not affiliated with DeepSeek**.

dsh is a developer preview; upstream explicitly states that breaking changes will come.
Read the script before running it — especially `[16] 卸载 / 清理`.

## License

[Apache License 2.0](LICENSE) © 2026 azerl7

This project is licensed under **Apache-2.0**.

Why not GPL/AGPL — the practical differences for anyone using it:

| | Apache-2.0 | AGPL-3.0 |
|---|---|---|
| Can it go into a closed-source commercial product | ✅ **yes** | ❌ must stay open source |
| Patent grant | ✅ **§3 grants patents** | ❌ none |
| Network-use clause | ❌ none | ✅ §13 is copyleft |
| Must ship | LICENSE text, NOTICE, copyright notice, change notices | the same, plus stronger copyleft |

**What this actually requires of you**:

- Ship `LICENSE` (already in this repo), `NOTICE` (already here) and the copyright notice
- **Note your changes** when you modify it (the commit message is enough)
- There is **no** copyleft — feel free to ship it inside a closed-source product

dsh itself is a separate DeepSeek project under the **MIT** license; the two do not
conflict — this script invokes dsh as a separate process and does not link or
modify its code.
