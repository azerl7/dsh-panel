# 在脚本里调用 dsh-panel.bat —— 调用规范

给自动化用的约定。`dsh-panel.bat` 本身既是交互式工具，也是可被脚本调用的命令行程序。

## 一、退出码约定

| 命令 | 退出码 0 | 退出码 1 |
|---|---|---|
| `start` | 服务就绪 | 启动失败 / 没抓到 token |
| `restart` | 新实例就绪 | 停不掉旧实例 / 端口没释放 |
| `stop` | 已停止（本来就没跑也算） | 停不掉 |
| `status` | 运行中 | 未运行 |
| `pid` | 输出 PID | 没在跑 |
| `url` | 输出 URL | 没在跑 / 没抓到 token |
| `wait [秒]` | 已就绪 | 超时 |
| `update [渠道]` | 更新完成 | 备份/安装失败 |
| `log` / `doctor` | 总是 0 | — |
| `autostart` | 已写入 | 写入失败 |
| `backup` | 备份完成 | 备份目录建不出来 |
| `uninstall` | 已完成 | 取消或失败 |
| `selftest` | 总是 0（结果看输出） | — |
| `debug` | 总是 0 | — |
| `noautostart` | 总是 0 | — |

## 二、排查用的两条命令

`selftest` 跑一遍脚本内部的关键子过程并打印结果，`debug` 打开 `echo on`
逐条回显。两者都**不进菜单**，用来定位「窗口一闪而过」的问题：

```bat
cmd /k dsh-panel.bat selftest
cmd /k dsh-panel.bat debug
```

## 三、三个「机器可读」命令

这三个的 **stdout 只有结果本身**，不会混进任何提示文字，可以直接被 `for /f` 捕获：

```bat
rem 拿 PID
for /f %%p in ('call "D:\work\dsh-panel.bat" pid') do set "DSHPID=%%p"

rem 拿启动地址
for /f %%u in ('call "D:\work\dsh-panel.bat" url') do set "DSHURL=%%u"

rem 等就绪（最多 120 秒）
call "D:\work\dsh-panel.bat" wait 120
if errorlevel 1 (
    echo [ERR] dsh 120 秒内没起来
    exit /b 1
)
```

## 四、调用规范（踩坑点）

### 1. 调 .bat 必须加 `call`

```bat
call "D:\work\dsh-panel.bat" start
```

不加 `call` 的话控制权会**转交**过去且不返回，你后面的代码根本不会执行。

### 2. 不要用 `start "" "dsh-panel.bat" start`

`start` 会立刻返回且不等待，你的脚本会在 dsh 还没起来时继续往下跑。
`start` 是用来「开新窗口」的，不是用来「调命令」的。

### 3. `start` / `restart` 是阻塞的

它们会一直等到服务真正就绪（最多 60 秒）才返回。
所以「调用返回 = 服务可用」，不需要自己再轮询。

dsh 冷启动在 Windows 上实测 17~23 秒，60 秒够用。
机器特别慢的话先 `dsh-panel.bat wait 120` 兜一下。

### 4. `stop` 是按端口精确定位的

不会误杀你机器上别的 node 进程。
但如果旧实例当初是管理员启动的，普通用户杀不掉 → 返回 1，
这时用管理员跑一次 `stop` 即可，之后全程普通用户。

---

## 四点五、更新 dsh

```bat
rem 交互式更新（默认 next 渠道）
call "D:\work\dsh-panel.bat" update
if errorlevel 1 (
    echo [ERR] 更新失败
    exit /b 1
)

rem 无人值守：钉死版本
call "D:\work\dsh-panel.bat" update 0.1.5-rc.2
```

**注意**：`update` 会**先停掉正在运行的 dsh**，装完再起回来。
所以别把 `update` 和 `start` 放在同一段脚本里连着跑。

更新前会自动备份 `~/.dsh` 到 `~/.dsh-backup-<时间戳>/`，
因为跨版本会把会话日志改写成新格式，旧版读不回来。

## 五、实战模板

### 模板 A：幂等启动（最常用）

```bat
@echo off
setlocal
call "D:\work\dsh-panel.bat" start
if errorlevel 1 (
    echo [ERR] dsh 启动失败，看日志: %USERPROFILE%\.dsh\logs\web.log
    exit /b 1
)
echo [OK] dsh 已就绪
rem ... 你的逻辑 ...
endlocal
```

`start` 遇到「已在运行」会跳过并返回 0，所以可以随便重复调用。

### 模板 B：CI 风格 —— 起服务 → 干活 → 收摊

```bat
@echo off
setlocal
set "DSH=D:\work\dsh-panel.bat"

call "%DSH%" start
if errorlevel 1 exit /b 1

rem ---- 你的任务 ----
for /f %%u in ('call "%DSH%" url') do set "DSHURL=%%u"
echo 使用地址: %DSHURL%
rem ... 具体操作 ...

rem ---- 收摊 ----
call "%DSH%" stop
endlocal
```

### 模板 C：只想要地址，不想开浏览器

```bat
for /f %%u in ('call "D:\work\dsh-panel.bat" url') do set "DSHURL=%%u"
start "" "%DSHURL%"
```

`url` 命令**不会**自己开浏览器（这是跟交互式菜单的差别），
开不开由你的脚本决定。

### 模板 D：探活 / 健康检查

```bat
@echo off
call "D:\work\dsh-panel.bat" status >nul 2>&1
if errorlevel 1 (
    echo DOWN
    exit /b 1
)
echo UP
```

或者要 JSON 风格的探活，直接用端口：

```bat
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":3080 " ^| findstr "LISTENING"') do (
    echo UP, pid=%%p
    exit /b 0
)
echo DOWN
exit /b 1
```

### 模板 E：Windows 计划任务里跑

```cmd
schtasks /create /tn "MyJob" /tr "cmd /c D:\work\myjob.bat" /sc daily /st 03:00 /f
```

任务里调 `dsh-panel.bat` 时，**一定要用绝对路径**（计划任务的 PATH 跟你交互式 cmd 不一样）。

---

## 六、PowerShell 调用

```powershell
# 启动并检查
& "D:\work\dsh-panel.bat" start
if ($LASTEXITCODE -ne 0) { throw "dsh 启动失败" }

# 拿值
$dshPid = (& "D:\work\dsh-panel.bat" pid).Trim()
$dshUrl = (& "D:\work\dsh-panel.bat" url).Trim()

# 等就绪
& "D:\work\dsh-panel.bat" wait 120
if ($LASTEXITCODE -ne 0) { throw "dsh 超时未就绪" }
```

注意：PowerShell 里 `&` 调用 .bat 后，`$LASTEXITCODE` 就是它的退出码。✓

---

## 七、如果只是想「跑个任务」而不是「常驻服务」

那就别起 Web UI 了，dsh 有 headless profile —— 一次性的，输出结果就退出，
适合放进 CI / 定时任务：

```cmd
dsh --profile headless "审计当前目录的 SQL 注入风险，把结论写到 report.md"
```

特点：

- **不需要** 3080 端口，不需要 Web UI，不需要本脚本
- 直接把最终答案打印到 stdout
- 需要先配好模型 API Key（Settings → Models，或者 `~/.dsh/.env` 里写 `DEEPSEEK_API_KEY=sk-xxx`）
- 适合：`dsh --profile headless "..." > result.md`

什么时候用哪个：

| 场景 | 用什么 |
|---|---|
| 想要一个能点开就用的 Web 界面 | `dsh-panel.bat start`（常驻） |
| 定时跑一次分析、生成报告 | `dsh --profile headless "..."` |
| 交互式聊天、让 agent 改代码 | Web UI 或 `dsh --profile tui` |
