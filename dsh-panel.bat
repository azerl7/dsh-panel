@echo off
setlocal EnableDelayedExpansion
rem     chcp 改的是「整个控制台窗口」的代码页，不是进程里的东西 ——
rem     不记下来还原的话，用户回到 cmd 提示符还是 936，
rem     原本用 UTF-8(65001) 的人会看到一片乱码。
set "OLDCP="
for /f "tokens=2 delims=:" %%a in ('chcp') do set "OLDCP=%%a"
set "OLDCP=%OLDCP: =%"
chcp 936 >nul
echo.
rem     本次运行专用的临时目录 —— 名字带随机数，别再用固定名。
rem     固定名（比如 dsh-panel-hidden.vbs）会被别的进程抢占或替换，
rem     脚本以管理员身份跑的时候尤其危险。
set "TMPD=%TEMP%\dsh-panel-%RANDOM%%RANDOM%"
if not exist "%TMPD%\" mkdir "%TMPD%" >nul 2>&1
if not exist "%TMPD%\" set "TMPD=%TEMP%"
rem ===================================================================
rem  dsh-panel.bat  --  DeepSeek Harness (dsh) Windows 管理面板
rem
rem  Copyright (C) 2026  azerl7
rem
rem  Licensed under the Apache License, Version 2.0 (the "License");
rem  you may not use this file except in compliance with the License.
rem  You may obtain a copy of the License at
rem
rem      http://www.apache.org/licenses/LICENSE-2.0
rem
rem  Unless required by applicable law or agreed to in writing, software
rem  distributed under the License is distributed on an "AS IS" BASIS,
rem  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
rem  See the License for the specific language governing permissions and
rem  limitations under the License.
rem
rem  dsh-panel 是第三方工具，与 DeepSeek 官方无关联。
rem
rem ---------- 调试日志 ----------
rem     排查问题时开着它，日志会写到「当前所在目录」的 dsh-panel-debug.log；
rem     当前目录写不了（比如在 Program Files 里跑）就自动退回脚本所在目录。
rem     每次运行覆盖一份，日志开头记着脚本路径，找不丢。
rem     后台常驻实例（__run__）另写一份 dsh-panel-run.log —— 必须分开：
rem     更新流程最后会拉起后台实例，它一启动就覆盖同一个日志文件，
rem     会把整个更新过程记录抹掉（踩过一次：日志只剩最后几行）。
rem     先判断是不是追踪子进程（__trace_<子命令>）——
rem     逐个精确匹配，不用「剥掉固定前缀」那种替换写法 ——
rem     cmd 解析「替换串里再套一个 %变量%」的行为不可靠，
rem     认不出来的时候会把内容整段变成那个变量名。
rem     精确匹配还有个好处：只有真的传了 __trace_* 才会开回显，
rem     普通命令（尤其是菜单模式，参数为空）绝不会误开 echo on。
set "TRACE=0"
set "TRACECMD=%~1"
if /i "%~1"=="__trace_update"    set "TRACE=1"
if /i "%~1"=="__trace_install"   set "TRACE=1"
if /i "%~1"=="__trace_backup"    set "TRACE=1"
if /i "%~1"=="__trace_start"     set "TRACE=1"
if /i "%~1"=="__trace_restart"   set "TRACE=1"
if /i "%~1"=="__trace_stop"      set "TRACE=1"
if /i "%~1"=="__trace_status"    set "TRACE=1"
if /i "%~1"=="__trace_plugins"   set "TRACE=1"
if /i "%~1"=="__trace_doctor"    set "TRACE=1"
set "LOGNAME=dsh-panel-debug.log"
if /i "%~1"=="__run__" set "LOGNAME=dsh-panel-run.log"
rem     追踪子进程必须用自己的日志文件 —— 跟追踪父进程写同一个名字，
rem     父子会互相截断，追踪日志直接就废了。
if "!TRACE!"=="1" set "LOGNAME=dsh-panel-trace-child.log"
rem     日志文件的位置挪到下面 LOG_DIR 定义之后设置（见「调试日志文件」那段）——
rem     原因：%CD% 可能是共享盘 / U 盘根，日志里有脚本绝对路径、DSH_HOME、
rem     npm registry、代理地址，落在别人也能读的地方等于自己公开。
set "TRACELOG=1"
rem     追踪模式：内部用 __trace_<子命令> 进来，打开命令回显，
rem     由外层 trace 子命令把整个过程收进日志文件。
if "!TRACE!"=="1" echo on
rem
rem  直接运行（双击）→ 进入交互式菜单
rem  也可带子命令：
rem    生命周期  start / restart / stop / status / url / pid / wait
rem    安装维护  install / update / backup / uninstall / doctor
rem    插件      plugins / pluginadd / remove / usage
rem    自启      autostart / noautostart
rem    日志      log / trace 子命令 / debug / selftest
rem    未知命令直接报错退出（退出码 2），不会误启动服务
rem
rem ---------- 副作用一览（动手前先看一眼）----------
rem    install       装/升 Node、pnpm、dsh；可能改 npm prefix、动当前进程 PATH
rem    update        停服 -> 备份 -> 装 -> 比对版本 -> 重新拉起；失败会中止
rem    backup        只读 DSH_HOME，在 DSH_HOME/backup 下建快照
rem    uninstall     不可逆：按勾选删配置/凭据/会话/profile，备份搬到 .dsh-archive
rem    pluginadd     装插件（走 pnpm），先备份 profile 配置
rem    remove        卸插件（走 pnpm），先备份 profile 配置
rem    autostart     在「启动文件夹」写一个 VBS，登录时后台拉起 dsh
rem    start / stop  启停后台 dsh 服务；stop 只杀确认是 dsh 的进程
rem
rem ---------- 已知限制 ----------
rem    1. 本文件必须是 ANSI/GBK 编码，存成 UTF-8 中文会被 cmd 截断成命令
rem    2. 脚本运行期间控制台代码页是 936，退出时会自动还原
rem    3. 临时文件放在「本次运行专属」的临时目录里，退出时自动清理
rem    4. 权限判定看进程的高完整性级别，本身不需要管理员权限
rem
rem ---------- 给二次开发者的约定 ----------
rem    子过程   :xxx 一律用 exit /b 0 / 1 返回，不要直接 exit
rem    展开方式 可能在同一括号块里被重新赋值的变量一律用 !VAR!，别用 %VAR%
rem    写日志   走 :dlog，别自己拼 echo（会被 % 和 & 打断）
rem    变量前缀 U=update/uninstall 共用（历史遗留），BK/UP/RM=三套备份，
rem              T1..T10=卸载项状态位，I=状态探测
rem
rem  ★★ 本文件必须是 ANSI/GBK 编码（记事本「另存为 -> 编码 -> ANSI」）
rem     千万别存成 UTF-8：cmd 用 GBK 硬解 UTF-8 会把多字节截断，
rem     碎片被当成命令执行，报 "xxx is not recognized as an internal or external command"
rem
rem  ★ 全程不需要管理员权限：
rem     登录自启走「启动文件夹」(用户级)，不碰 schtasks（那个必须管理员）
rem     脚本启动时自动去掉自身的 Mark of the Web 标记
rem
rem  ★ 给脚本调用用的约定：
rem     退出码  0 = 目标状态已达成，1 = 失败
rem     url / pid 的 stdout 只有结果本身，可直接被 for /f 捕获
rem     start / restart 会阻塞到服务真正就绪才返回
rem ===================================================================

set "SCRIPT=%~f0"
set "DSH_SCRIPT=%~f0"
rem ---------- dsh 的数据目录（可用 DSH_HOME 环境变量改）----------
rem     下面所有跟 dsh 数据有关的路径都从 %DSH_HOME% 推，别再写死 %USERPROFILE%\.dsh
if not defined DSH_HOME set "DSH_HOME=%USERPROFILE%\.dsh"
set "LOG_DIR=%DSH_HOME%\logs"
set "LOG=%LOG_DIR%\dsh-panel.log"
rem ---------- 调试日志文件 ----------
rem     日志写到 DSH_HOME\logs（用户私有目录），不再默认写「当前目录」——
rem     当前目录可能是共享盘 / U 盘根；日志里有脚本绝对路径、DSH_HOME、
rem     npm registry、代理地址，落在别人也能读的地方等于自己公开。
rem     写不到就退回脚本所在目录；再不行就不写（:dlog 会自动跳过）。
if not exist "%LOG_DIR%\" mkdir "%LOG_DIR%" >nul 2>&1
if exist "%LOG_DIR%\" set "LOGFILE=%LOG_DIR%\%LOGNAME%"
if not defined LOGFILE set "LOGFILE=%~dp0%LOGNAME%"
2>nul >"%LOGFILE%" echo.
if not exist "%LOGFILE%" set "LOGFILE="
set "VBS=%TMPD%\hidden.vbs"
rem     我们自己启动 dsh 时把它的 PID 记在这儿 ——
rem     下次认端口上的进程就不用每次起 PowerShell 查命令行了
set "DSHPIDFILE=%TMPD%\dshpid.txt"
set "PORT=3080"
rem     ★ 「开始菜单」是本地化目录 —— 中文 Windows 的真实路径是
rem       %APPDATA%\Microsoft\Windows\「开始菜单」\Programs\Startup。
rem       硬编码英文路径在中文系统上**根本不存在**：脚本会「成功」地把 VBS
rem       写进一个 Windows 永远不会执行的目录 —— 自启形同虚设，用户却以为
rem       已经开好了（而且取消自启时去真目录里删，当然找不到）。
rem       取真实路径要用系统 API，与系统语言无关。
set "STARTUP="
for /f "usebackq delims=" %%d in (`powershell -NoProfile -Command "[Environment]::GetFolderPath('Startup')" 2^>nul`) do set "STARTUP=%%d"
if not defined STARTUP set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"
rem     ★ AUTOVBS 必须在 STARTUP 解析之后，否则拿到的还是旧的 STARTUP
set "AUTOVBS=%STARTUP%\DSH-Panel.vbs"
rem ---------- dsh 的 profile（插件都装在 profile 目录下）----------
set "PROFILE=web"
set "PROFDIR=%DSH_HOME%\profiles\%PROFILE%"
set "INMENU="
set "PICK="
set "RC=0"
rem ---------- 旧版本名清理（项目原名 dsh-web，改名后的一次性迁移）----------
rem     旧登录自启指向的是旧脚本路径，留着每次开机都会报错，直接清掉；
rem     旧日志改名保留而不是删 —— 日志是数据，不是名字残留。
if exist "%STARTUP%\DSH-Web.vbs" (
    del /f /q "%STARTUP%\DSH-Web.vbs" >nul 2>&1
    echo [DSH] 已清理旧版登录自启 %STARTUP%\DSH-Web.vbs
)
if exist "%TEMP%\dsh-web-hidden.vbs" del /f /q "%TEMP%\dsh-web-hidden.vbs" >nul 2>&1
if exist "%LOG_DIR%\dsh-web.log" (
    move /y "%LOG_DIR%\dsh-web.log" "%LOG_DIR%\dsh-web.log.old" >nul 2>&1
)
if exist "%~dp0dsh-web-ansi.bat" del /f /q "%~dp0dsh-web-ansi.bat" >nul 2>&1
rem ---------- 遥测 ----------
rem     官方默认 DSH_TELEMETRY_MODE=FEEDBACK_ONLY，只在提交反馈时上传，
rem     对 CLI 版影响很小。本脚本后台常驻、静默运行，默认直接关掉更省心。
rem     注意：下面这行设的是 DSH_TELEMETRY_DISABLED=1 —— 那是「彻底关闭」，
rem     比官方的 FEEDBACK_ONLY 更严格，和上面说的不是一回事。
rem     想跟随官方默认：把下面这行改成 set "DSH_TELEMETRY_MODE=FEEDBACK_ONLY"
if not defined DSH_TELEMETRY_MODE if not defined DSH_TELEMETRY_DISABLED set "DSH_TELEMETRY_DISABLED=1"

rem ---------- 当前是否以管理员身份运行（仅用于诊断提示）----------
rem     别用 net session 判管理员 —— 它依赖本机 Server 服务(lanmanserver)
rem     在跑，服务停了的机器上管理员也会被判成普通用户。
rem     看进程的高完整性级别 SID 更准：S-1-16-12288 = High Mandatory Level。
set "IS_ADMIN=0"
whoami /groups 2>nul | findstr /c:"S-1-16-12288" >nul 2>&1 && set "IS_ADMIN=1"

rem ---------- 定位 dsh（装之前就找不到也没关系，其它功能照常用）----------
call :resolve_dsh

rem ---------- 调试日志 ----------
rem     日志写到脚本所在目录，每次运行覆盖一份。
rem     排查时用 dsh-panel.bat trace update 能拿到完整过程。
call :dlog "构建: fix15-20261216 | 自启路径=系统API(修中文系统失效) | 重定向=2-nul在前 | dsh调用=子进程+硬超时 | 备份/删除=有进度反馈 | 插件取数=有降级提示 | 盘符守卫=按剩余串判断 | 备份目录=%USERPROFILE%\.dsh-backup | 安全=registry强制https/下载先验签/robocopy加XJ/备份收紧ACL/日志改私有目录/备份前校验源目录"
call :dlog "==== dsh-panel 调试日志 ===="
call :dlog "时间: %DATE% %TIME%"
call :dlog "脚本: %~f0"
rem     用 %1..%9 而不是 %* —— %* 会把用户自带的引号一起带进来，
rem     提前闭合本行的引号，& | > 就被 cmd 当成命令分隔符了。
call :dlog "参数: %1 %2 %3 %4 %5 %6 %7 %8 %9"
call :dlog "当前目录: %CD%"
call :dlog "DSH_HOME = %DSH_HOME%"
call :dlog "DSH_CMD  = %DSH_CMD%"
call :dlog "DSH_DIR  = %DSH_DIR%"
call :dlog "PMGR     = %PMGR%"
call :dlog "NODEVER  = %NODEVER%"

rem ---------- 参数分发 ----------
rem  无参 -> 交互式菜单；带子命令 -> 直接执行。顺序与菜单显示一致。
if "%~1"=="" goto :menu
if /i "%~1"=="__run__"     goto :run
rem --- 追踪子命令：__trace_<子命令> -> 对应的功能段 ---
rem     必须逐个列出来 —— 分发表没有通配符，漏掉一个的话
rem     它会顺序落到下面的 :run，把服务前台拉起来。
if /i "%~1"=="__trace_update"    goto :update
if /i "%~1"=="__trace_install"   goto :install
if /i "%~1"=="__trace_backup"    goto :backup
if /i "%~1"=="__trace_start"     goto :start
if /i "%~1"=="__trace_restart"   goto :restart
if /i "%~1"=="__trace_stop"      goto :stop
if /i "%~1"=="__trace_status"    goto :status
if /i "%~1"=="__trace_plugins"   goto :plugins
if /i "%~1"=="__trace_doctor"    goto :doctor
if /i "%~1"=="trace"       goto :trace
if /i "%~1"=="install"     goto :install
if /i "%~1"=="backup"      goto :backup
if /i "%~1"=="start"       goto :start
if /i "%~1"=="restart"     goto :restart
if /i "%~1"=="stop"        goto :stop
if /i "%~1"=="url"         goto :url
if /i "%~1"=="status"      goto :status
if /i "%~1"=="log"         goto :log
if /i "%~1"=="plugins"     goto :plugins
if /i "%~1"=="usage"       goto :usage
if /i "%~1"=="autostart"   goto :autostart
if /i "%~1"=="noautostart" goto :noautostart
if /i "%~1"=="update"      goto :update
if /i "%~1"=="pluginadd"   goto :pluginadd
if /i "%~1"=="remove"      goto :remove
if /i "%~1"=="uninstall"   goto :uninstall
if /i "%~1"=="doctor"      goto :doctor
rem --- 下面三个只给脚本调用，不进菜单 ---
if /i "%~1"=="debug"       goto :debug
if /i "%~1"=="pid"         goto :pid
if /i "%~1"=="wait"        goto :wait
if /i "%~1"=="selftest"    goto :selftest

rem --- 未知命令：必须在这里收尾 ---
rem     分发表没有 default 分支的话，任何拼错的命令名都会顺序执行到
rem     下面的 :run —— 那会把 dsh 服务前台拉起来并一直阻塞，看着像卡死。
echo [DSH] 未知命令: "%~1"
echo        用法: dsh-panel.bat [命令] [参数]   直接运行则进入菜单
echo        命令: install / start / restart / stop / status / url / pid / log /
echo              plugins / usage / backup / autostart / noautostart / update /
echo              pluginadd / remove / uninstall / doctor / trace
set "RC=2"
goto :after

rem ===================================================================
rem  子进程：真正跑 dsh 的地方（被 wscript 隐藏拉起）
rem  这个 cmd 是隐藏的，任务管理器里能看到它，那不是"窗口"
rem ===================================================================




:run
rem  这里故意不加 call：dsh.cmd 是个 .bat，不加 call 时控制权就交给它，
rem  本来就是我们要的效果 —— 这个隐藏 cmd 会一直挂着当 dsh 服务的宿主，
rem  dsh 退出时它也跟着结束，不留孤儿进程。
rem     隐藏窗口里没人看得见报错 —— 日志目录不存在的话重定向会失败，
rem     dsh 的输出全丢掉，所以这里必须自己把目录建出来。
chcp 936 >nul
cd /d "%~dp0"
if not exist "%LOG_DIR%\" mkdir "%LOG_DIR%" >nul 2>&1
if not exist "%LOG_DIR%\" set "LOG=%TEMP%\dsh-panel.log"
"%DSH_CMD%" web --no-open --port %PORT% > "%LOG%" 2>&1
rem     服务退出了 —— 把本次运行的临时目录清掉。
if exist "%TMPD%\" rd /s /q "%TMPD%" >nul 2>&1
exit /b
rem ===================================================================
rem  交互式菜单
rem ===================================================================





rem ===================================================================
rem  追踪模式入口
rem    用法: dsh-panel.bat trace update
rem    会把整个更新过程（含每一条命令、每个变量变化、外部程序输出）
rem          全部收进脚本所在目录的 dsh-panel-debug.log
rem ===================================================================


:trace
rem     追踪输出单独一个文件 —— 不能跟父进程的调试日志、子进程的调试日志
rem     用同一个名字，否则三方互相截断，追踪日志就废了。
set "TRACEOUT=%LOG_DIR%\dsh-panel-trace.log"
if not exist "%LOG_DIR%\" mkdir "%LOG_DIR%" >nul 2>&1
if not exist "%LOG_DIR%\" set "TRACEOUT=%~dp0dsh-panel-trace.log"
2>nul >"%TRACEOUT%" echo.
if not exist "%TRACEOUT%" set "TRACEOUT="
if not "%~2"=="" goto :trace_go
echo 用法: dsh-panel.bat trace ^<子命令^>
echo        可追踪: update / install / backup / start / restart / stop / status / plugins / doctor
exit /b 1

:trace_go
call :dlog "追踪子命令: %~2"
2>nul >>"%TRACEOUT%" echo ==== dsh-panel 追踪 %DATE% %TIME% ====
2>nul >>"%TRACEOUT%" echo 子命令 : %~2 %~3 %~4 %~5
2>nul >>"%TRACEOUT%" echo 脚本   : %~f0
2>nul >>"%TRACEOUT%" echo 当前目录: %CD%
2>nul >>"%TRACEOUT%" echo.
cmd /c "%~f0" __trace_%~2 %~3 %~4 %~5 %~6 %~7 %~8 %~9 >> "%TRACEOUT%" 2>&1
echo.
echo   追踪完成，日志在: "%TRACEOUT%"
exit /b 0


rem ===================================================================
rem  日志子过程
rem ===================================================================


:dlog
rem  %1 = 要记的内容
rem  这里必须用 set /p 配 <nul 写，不能用 echo 拼 %~1 ——
rem  %~1 会把引号剥掉，内容里只要出现管道符或重定向符，
rem  cmd 就会当成管道或重定向，整行结构被改写，脚本会当场崩掉。
rem  set /p 的内容整体留在双引号里，这些字符都只是字面量。
rem  进出都把 errorlevel 原样还回去，日志子程序不改调用方的语义。
rem     内容里还有三个坑，这里一并躲开（全程不做字符串替换）：
rem     1. 内容里的 " 会闭合 set /p 的参数引号 ——
rem        用延迟展开把内容插进去：延迟展开发生在引号解析之后，
rem        插进来的 " 不会把引号配对搞乱。
rem     2. 内容里的 ! 会被延迟展开吃掉 ——
rem        先用「关掉延迟展开」把原文取出来存进 DLG1，
rem        再切回「打开延迟展开」经 !DLG1! 插进命令行；
rem        延迟展开的结果不会被二次扫描，内容里的 ! 也就留住了。
rem     3. 内容如果以 = 开头（比如 "==== dsh-panel 调试日志 ===="），
rem        set /p 会把第一个 = 当成「变量名=提示」的分割符，
rem        剩下的提示就被当成变量名 —— 变量名里带空格是非法的，
rem        cmd 会直接报「命令语法不正确」，内容也一个字都写不进去。
rem        所以提示前面永远先放 "[日期 时间] "，
rem        保证第一个 = 后面紧跟的不是 =。
rem     绝对不要用「百分号变量:查找串=替换串」这种替换来干这件事 ——
rem     cmd 解析「替换串里再套一个 %变量%」的行为不可靠，
rem     实测会把整段内容变成那个变量名（日志里全是 "DLGQT"）。
setlocal DisableDelayedExpansion
set "DLGEC=%errorlevel%"
set "DLG1=%~1"
setlocal EnableDelayedExpansion
set "DLG2=!DLG1!"
if not defined LOGFILE (endlocal & endlocal & exit /b %DLGEC%)
if not defined TRACELOG (endlocal & endlocal & exit /b %DLGEC%)
2>nul >>"%LOGFILE%" <nul set /p "=[%DATE% %TIME%] !DLG2!"
2>nul >>"%LOGFILE%" echo.
endlocal & endlocal & exit /b %DLGEC%


:dlogcat
rem  %1 = 文件路径，把内容追加进日志
rem  这里绝不能把文件内容逐行塞进 echo —— 内容来自 npm 输出，
rem  里面可能有管道符或重定向符，一旦进到命令行里就会把整行结构改写，
rem  脚本会当场崩掉（已经踩过：查 dist-tags 时写原始输出就崩在这）。
rem  直接 type 追加，字节原样拷贝，不经过任何命令解析。
if not defined LOGFILE exit /b
call :path_exists "%~1"
if errorlevel 1 exit /b
call :dlog "  | ---- 文件内容开始 ----"
>>"%LOGFILE%" type "%~1"
exit /b


:path_exists
rem  路径存在性：文件和目录都认。
rem  cmd 的 if exist 对目录必须用「结尾带反斜杠」才准 ——
rem  if exist "DIR" 判的是同名文件，对目录永远是假；
rem  写 if exist "DIR\NUL" 也不行（NUL 是设备名，FindFirstFile 枚举不到）。
rem  退出码：0 = 存在，1 = 不存在
if exist "%~1\" exit /b 0
if exist "%~1" exit /b 0
exit /b 1



:menu
set "INMENU=1"
call :port_pid
if not defined PORT_PID (
    set "RUNSTATE=未运行"
) else (
    call :is_dsh_pid
    if "!IS_DSH_PID!"=="1" (set "RUNSTATE=运行中 ^(PID !PORT_PID!^)" ) else (set "RUNSTATE=端口被占用 ^(PID !PORT_PID!^)" )
)
if exist "%AUTOVBS%" (set "AUTOSTATE=已开启") else (set "AUTOSTATE=未开启")

if not defined DBG cls
echo.
echo  ============================================================
echo     DeepSeek Harness ^(dsh^)  管理面板
echo  ============================================================
echo     当前状态 : !RUNSTATE!    端口 : %PORT%    自启 : !AUTOSTATE!
echo     工作目录 : %~dp0
echo  ============================================================
echo.
echo     装  [01] 安装运行环境  Node / pnpm / dsh 一键补齐
echo.
echo     备  [02] 备份          给 DSH_HOME 拍一份快照
echo.
echo     控  [03] 启动          零窗口后台拉起 dsh
echo         [04] 重启          停掉当前实例再拉起新的
echo         [05] 停止          结束 dsh，释放端口
echo.
echo     看  [06] 打开 Web UI   取启动地址并在浏览器打开
echo         [07] 查看状态      端口 / PID / 自启状态
echo         [08] 查看日志      最后 60 行
echo         [09] 查看插件      列出 profile 里装了什么
echo         [10] 查看资源占用  内存 / CPU / 磁盘
echo.
echo     改  [11] 登录自启      开启（用户级，不需要管理员）
echo         [12] 取消自启
echo         [13] 更新 dsh      升级前自动备份，可回滚
echo         [14] 安装插件      按包名装（依赖 pnpm）
echo         [15] 删除插件      按包名卸载（先备份 profile 配置）
echo.
echo     卸  [16] 卸载 / 清理   卸载本体 / 清数据 / 删备份
echo.
echo     诊  [17] 环境体检      权限 / dsh 路径 / pnpm / MOTW / 端口
echo.
echo         [0] 退出
echo  ============================================================
echo.
set "PICK="
rem     stdin 到 EOF 时 set /p 会返回错误码 1 并且不碰 PICK；
rem     不接住的话就是「无效选项 -> 睡一秒 -> 重画菜单」无限循环。
rem     先用 cmd /c exit 0 把错误码明确清成 0，再判断 set /p 读到了没有。
cmd /c exit 0
set /p "PICK=     请输入编号后回车（01 或 1 都行）: "
if errorlevel 1 (
    echo.
    echo     没有读到输入（标准输入已结束），退出。
    set "RC=1"
    goto :after
)
call :norm

rem ---------- 菜单分发 ----------
rem  顺序必须和上面菜单显示、以及本文件里功能段的先后完全一致。
rem
rem  ★ 菜单排序规则（新增选项请照这个来，别随便塞）
rem    按「用户动机的自然顺序」分七段，段内先主流程后辅助：
rem      装  一次性前置动作      install
rem      备  保命快照            backup
rem      控  进程生命周期        start -> restart -> stop
rem      看  只读观察            open -> status -> log -> plugins -> usage
rem      改  会改配置或装卸      autostart -> noautostart -> update -> pluginadd -> remove
rem      卸  不可逆的终态操作    uninstall
rem      诊  排障                doctor
rem      退  退出
rem
rem    ★ 增删任何一个功能后，都要按上面的规则把全部功能重新过一遍，
rem      不要就地插一个 —— 编号会全体顺延，文档和校验器也要跟着改。
rem    新增选项的流程：
rem      1. 先判断它属于哪一段
rem      2. 插到该段对应的位置，编号顺延（两位补零）
rem      3. 同步改三处：菜单显示 / 这里的分发表 / 本文件里功能段的位置
rem
if /i "%PICK%"=="1"           goto :install
if /i "%PICK%"=="install"     goto :install
if /i "%PICK%"=="2"           goto :backup
if /i "%PICK%"=="backup"      goto :backup
if /i "%PICK%"=="3"           goto :start
if /i "%PICK%"=="start"       goto :start
if /i "%PICK%"=="4"           goto :restart
if /i "%PICK%"=="restart"     goto :restart
if /i "%PICK%"=="5"           goto :stop
if /i "%PICK%"=="stop"        goto :stop
if /i "%PICK%"=="6"           goto :m_open
if /i "%PICK%"=="open"        goto :m_open
if /i "%PICK%"=="url"         goto :m_open
if /i "%PICK%"=="7"           goto :status
if /i "%PICK%"=="status"      goto :status
if /i "%PICK%"=="8"           goto :log
if /i "%PICK%"=="log"         goto :log
if /i "%PICK%"=="9"           goto :plugins
if /i "%PICK%"=="plugins"     goto :plugins
if /i "%PICK%"=="10"          goto :usage
if /i "%PICK%"=="usage"       goto :usage
if /i "%PICK%"=="11"          goto :autostart
if /i "%PICK%"=="autostart"   goto :autostart
if /i "%PICK%"=="12"          goto :noautostart
if /i "%PICK%"=="noautostart" goto :noautostart
if /i "%PICK%"=="13"          goto :update
if /i "%PICK%"=="update"      goto :update
if /i "%PICK%"=="14"          goto :pluginadd
if /i "%PICK%"=="pluginadd"   goto :pluginadd
if /i "%PICK%"=="15"          goto :remove
if /i "%PICK%"=="remove"      goto :remove
if /i "%PICK%"=="16"          goto :uninstall
if /i "%PICK%"=="uninstall"   goto :uninstall
if /i "%PICK%"=="17"          goto :doctor
if /i "%PICK%"=="doctor"      goto :doctor
if /i "%PICK%"=="0"           goto :m_exit
if /i "%PICK%"=="q"           goto :m_exit
if /i "%PICK%"=="exit"        goto :m_exit

echo.
echo     无效选择，请重新输入。
timeout /t 1 /nobreak >nul 2>&1 || ping -n 2 127.0.0.1 >nul 2>&1
goto :menu


:m_exit
echo.
echo     已退出。
rem     菜单模式下 :cleanup 不动代码页（还在打印中文，换回去会乱码），
rem     所以这里自己收尾。
if defined OLDCP chcp %OLDCP% >nul 2>&1
if defined TMPD if exist "%TMPD%\" rd /s /q "%TMPD%" >nul 2>&1
exit /b


:m_open
call :url
if errorlevel 1 (
    echo [DSH] 没拿到启动地址，服务可能没在跑。
    rem  ★ 失败也要把退出码置 1 —— 文件头写明「0=达成，1=失败」，
    rem    自动化调用方靠这个判断，不能失败还报成功。
    set "RC=1"
    goto :after
)
start "" "!LASTURL!"
echo [DSH] 已在浏览器打开。
goto :after


rem ===================================================================
rem  安装运行环境 —— Node / pnpm / dsh 一键补齐
rem  用法: dsh-panel.bat install [latest|next|<具体版本>]

rem  几个设计点：
rem    1. 先查 Node 版本 —— 要求以 npm 上发布包的 engines 字段为准，现查现显示，不写死
rem    2. 查 npm 全局目录，落在 Program Files 下的话写不进去，要提示改到用户目录
rem    3. 装完要重新定位一次 dsh —— 本进程启动时它还没装
rem    4. 首次安装默认走 latest（稳定线），想试更新的预发布就选 alpha
rem ===================================================================




:install
echo.
echo  ==================== 安装运行环境 ====================
echo.   dsh 要三样东西才跑得起来：
echo.     Node.js                   跑 dsh 本体，版本要求下面会显示
echo.     pnpm                      插件通道完全靠它
echo.     dsh                       agent 框架本体
echo.   已经有的会跳过，缺什么补什么。
echo.

rem ---------- 1. Node 检查 ----------
rem     Node 版本要求以 npm 上发布包的 engines 字段为准 —— 官方会随时调整，
rem     写死版本号必然过时（已经害我们放过 Node 22，实际要求早就抬到 24+）。
rem     这里只做「明显太老」的预检，真正的判定交给安装时的 npm --engine-strict，
rem     那是唯一权威且不会误判的做法。
set "NODEVER="
for /f "delims=" %%v in ('node --version 2^>nul') do set "NODEVER=%%v"
if not defined NODEVER call :install_no_node
if not defined NODEVER (
    echo [DSH] !! 还是没有 node，dsh 跑不起来。
    goto :after
)
set "NODEREQ="
for /f "delims=" %%e in ('npm view @deepseek-ai/dsh engines.node --fetch-timeout=15000 --fetch-retries=0 2^>nul') do set "NODEREQ=%%e"
echo       Node 版本: !NODEVER!
rem     装之前先查环境 —— 不满足就先问用户要不要升级，别等装完才失败
call :u_precheck_env
if defined NODEMIN echo       dsh 要求  : Node !NODEMIN! 以上
if "!NODEOLD!"=="1" call :u_ask_env
if "!UPENVOK!"=="0" (
    set "RC=1"
    goto :after
)
set "NODEOK=1"
set "NMAJ="
for /f "tokens=1 delims=." %%m in ('node -p "process.versions.node" 2^>nul') do set "NMAJ=%%m"
if defined NMAJ if !NMAJ! LSS 20 set "NODEOK=0"
if not "!NODEOK!"=="1" (
    echo [DSH] !! Node 版本太老，dsh 跑不起来。
    echo       当前: !NODEVER!
    if defined NODEMIN (echo       要求: Node !NODEMIN! 以上) else (echo       要求: 见 npm 上发布包的 engines 字段)
    echo       去 https://nodejs.org/ 装个新的 LTS 再回来。
    goto :after
)

rem ---------- 2. npm 检查 ----------
where npm >nul 2>&1
if errorlevel 1 (
    echo [DSH] !! 找不到 npm。装完整版 Node.js 就自带 npm。
    goto :after
)

rem ---------- 3. 环境信息 ----------
set "NPMREG="
for /f "delims=" %%r in ('npm config get registry 2^>nul') do set "NPMREG=%%r"
set "NPMPREFIX="
for /f "delims=" %%p in ('npm config get prefix 2^>nul') do set "NPMPREFIX=%%p"
echo       npm 源   : !NPMREG!
echo       全局目录 : !NPMPREFIX!
set "NEEDADMIN=0"
echo !NPMPREFIX! | findstr /i /c:"Program Files" >nul 2>&1 && set "NEEDADMIN=1"
if "!NEEDADMIN!"=="1" (
    echo.
    echo [DSH] !! 全局目录在 Program Files 下，写入需要管理员权限。
    echo       建议改到用户目录，改完装起来就不用提权了:
    echo           npm config set prefix "%APPDATA%\npm"
    echo           （改完重开一个 cmd 窗口，再回来装）
    goto :after
)

rem ---------- 4. pnpm（dsh 插件通道的硬依赖）----------
set "PNPMVER="
for /f "delims=" %%v in ('pnpm --version 2^>nul') do set "PNPMVER=%%v"
if defined PNPMVER (
    echo       pnpm    : !PNPMVER!  ^(已装^)
) else (
    echo       pnpm    : 没装 —— dsh 的插件通道完全依赖它，现在装 ...
    call npm install -g pnpm
    if errorlevel 1 (
        echo.
        echo [DSH] !! pnpm 装不上。两条路选一条：
        echo        A. 用管理员身份跑一次:  npm install -g pnpm
        echo        B. 用 corepack:           corepack enable pnpm
        echo           注意 Node 25+ 已经不再自带 corepack，
        echo           要先 npm install -g corepack
        echo        装完新开一个 cmd 窗口，PATH 才会生效。
        set "RC=1"
        goto :after
    )
    set "PNPMVER="
    for /f "delims=" %%v in ('pnpm --version 2^>nul') do set "PNPMVER=%%v"
    if not defined PNPMVER (
        echo [DSH] !! pnpm 装上了但当前窗口调不到 —— PATH 没生效，新开一个 cmd 窗口。
        set "RC=1"
        goto :after
    )
    echo       pnpm    : !PNPMVER!  ^(装好了^)
)

rem ---------- 5. dsh ----------
call :resolve_dsh
set "NEEDDSH=0"
if "!DSH_MISSING!"=="1" (
    set "NEEDDSH=1"
    echo       dsh     : 没装，待会儿装
) else (
    call :up_version
    echo       dsh     : !CURVER!  ^(已装，要升级选菜单 [13]^)
)

rem ---------- 6. 装 dsh（已装就跳过）----------
rem     装 dsh 整段流程放进子过程 :do_install_dsh 做，
rem     成功/失败用 exit /b 的返回码告诉上层 ——
rem     这样上层永远能走到「7. 收尾」，不用从括号块里 goto 出去把流程走丢。
set "UPCH="
if not "%~2"=="" set "UPCH=%~2"
rem     显式给了版本号/渠道就一定要执行安装 —— 否则「已经装过」的时候
rem     install 0.3.0 会被静默跳过，用户以为装上了其实什么都没动。
if "!NEEDDSH!"=="1" call :do_install_dsh
if not "!NEEDDSH!"=="1" if not "!UPCH!"=="" call :do_install_dsh

rem ---------- 7. 收尾 ----------
echo.
echo [DSH] 运行环境已就绪：
echo       Node !NODEVER!    pnpm !PNPMVER!    dsh !CURVER!
echo.
echo       清理 npm 缓存 ...
call npm cache clean --force
echo.
set "ANS="
set /p "ANS=     现在就启动 dsh 吗?（y/N）: "
if /i "!ANS!"=="y" goto :launch
echo.
echo [DSH] 需要时用菜单 [03] 启动，或选 [11] 加登录自启。
goto :after


rem ===================================================================
rem  子过程：安装 dsh 本体
rem     入参 : UPCH（渠道：latest / next / 具体版本号，可为空）
rem     出参 : CURVER（装完后的版本号）、RC（1 表示失败）
rem     退出 : exit /b 0 = 成功，exit /b 1 = 失败
rem ===================================================================


:install_no_node
rem  一台机器上连 node 都没有 —— 问用户怎么装
echo [DSH] !! 找不到 node。
echo.
echo   [1] 装 nvm-windows ^(推荐^) —— 装完用 nvm 装 Node LTS，以后升级也走它
echo   [2] 用 winget 装 Node.js LTS —— 简单，但经常下载失败
echo   [3] 我自己来
set "UIN="
set /p "UIN=     请输入: "
call :dlog "首次安装 Node：用户选择 !UIN!"
if "!UIN!"=="1" (
    call :u_install_nvm
    if "!UPFIXOK!"=="1" (
        call :u_nvm_upgrade
        set "NODEVER="
        for /f "delims=" %%v in ('node --version 2^>nul') do set "NODEVER=%%v"
    )
    exit /b
)
if "!UIN!"=="2" (
    call :u_winget_upgrade
    exit /b
)
echo       请到 https://nodejs.org/ 下载安装 LTS 后重试。
exit /b


:do_install_dsh
call :pick_channel
if "!PICKCANCEL!"=="1" (
    echo.
    echo [DSH] 已取消安装，什么都没动。
    set "RC=0"
    exit /b 0
)
if "!PICKOK!"=="0" (
    set "RC=1"
    exit /b 1
)
echo       目标     : @deepseek-ai/dsh@!UPCH!
echo.
echo [DSH] 开始安装 ...
echo        首次安装要下载几百个包，可能要几分钟；
echo        期间屏幕不刷 npm 输出是正常的，装完会打印结果。
call :u_run_install
if errorlevel 1 (
    echo.
    echo [DSH] !! 安装失败。常见原因：
    echo        - 网络/镜像源不通: npm config set registry https://registry.npmjs.org
    echo        - 全局目录没写权限（见上面提示）
    echo        - Node 版本不够（见上面检查）
    echo        - npm 自己抽风: npm cache clean --force 之后重试
    call :u_show_log_tail
    set "RC=1"
    exit /b 1
)
call :u_scripts_check
call :u_show_log_tail
call :resolve_dsh
if "!DSH_MISSING!"=="1" (
    echo.
    echo [DSH] !! 装完了但还是找不到 dsh 命令。
    echo        多半是 PATH 还没生效 —— 新开一个 cmd 窗口再试。
    set "RC=1"
    exit /b 1
)
call :up_version
echo       dsh     : !CURVER!  ^(装好了^)
exit /b 0


rem ===================================================================
rem  启动
rem ===================================================================





rem ===================================================================
rem  备份 —— 给 DSH_HOME 拍一份快照
rem  用法: dsh-panel.bat backup
rem
rem  备份位置按官方规范放在 $DSH_HOME/backup/<时间戳>/
rem  官方把 backup 定为 $DSH_HOME 的五个类别之一，语义是
rem  「备份归档，用户随时可清空，不影响 harness 运行」。
rem ===================================================================


:backup
call :dlog "进入备份菜单"
echo.
echo  ==================== 备份 ====================
echo   DSH_HOME : %DSH_HOME%
echo   备份目录 : %USERPROFILE%\.dsh-backup\^<时间戳^>
echo.
echo   [1] 全量备份整个 DSH_HOME        推荐
echo   [2] 只备份配置 + 凭据            最小最快
echo   [3] 只备份配置 + 凭据 + 会话历史  会话最占地方
echo   [0] 返回
set "UIN="
set /p "UIN=     请输入: "
rem  使用 CALL 进入备份任务，任务结束后明确返回此处，再统一执行收尾。
rem  避免通过 GOTO 在主流程和子过程之间跳转，造成菜单模式下的控制流难以追踪。
if "!UIN!"=="1" call :bk_all
if "!UIN!"=="1" if errorlevel 1 set "RC=1"
if "!UIN!"=="2" call :bk_key
if "!UIN!"=="2" if errorlevel 1 set "RC=1"
if "!UIN!"=="3" call :bk_key2
if "!UIN!"=="3" if errorlevel 1 set "RC=1"
goto :after


rem ------------------------------------------------------------------
rem  全量备份
rem ------------------------------------------------------------------


:bk_all
echo.
echo   正在全量备份 DSH_HOME ...
call :bk_start
if not defined UPBK exit /b 1
set "BKSCOPE=全量 DSH_HOME"
rem  逐个顶层条目来 —— 每项前后都打一行，终端上一直有真实进度。
rem  不用 robocopy 自己那条进度条：它在多线程模式下经常不动，
rem  甚至一直显示 0，看着像卡死。robocopy 的输出仍然重定向走，
rem  免得几十行文件列表刷屏。
call :bk_all_items
rem  关键小文件单独再放一份到备份根目录，方便一眼找到
for %%f in (settings.yaml .credentials.yaml .env) do (
    if exist "%DSH_HOME%\%%f" (
        copy /y "%DSH_HOME%\%%f" "!UPBK!\" >nul 2>&1
        if errorlevel 1 set "BKPART=1"
    )
)
call :bk_end
exit /b 0


:bk_all_items
rem  全量备份 = 把 DSH_HOME 下的每个顶层条目各备一份。
rem  备份目录本身、cache、logs 要排除：
rem    backup 是备份产物（会套娃）；cache 是纯缓存（白占地方）；
rem    logs 是正在被 dsh 写的活文件，拷不动是常态。
for /f "usebackq delims=" %%d in (`dir /b /a:d "%DSH_HOME%" 2^>nul`) do (
    set "BKSKIP=0"
    if /i "%%d"=="backup" set "BKSKIP=1"
    if /i "%%d"=="cache" set "BKSKIP=1"
    if /i "%%d"=="logs" set "BKSKIP=1"
    if "!BKSKIP!"=="0" call :bk_add "%%d"
)
rem  顶层的单个文件（settings.yaml / .credentials.yaml / .env ...）
for /f "usebackq delims=" %%f in (`dir /b /a:-d "%DSH_HOME%" 2^>nul`) do (
    call :bk_add "%%f"
)
exit /b 0


:bk_key
echo.
echo   正在备份配置 + 凭据 ...
call :bk_start
if not defined UPBK exit /b 1
set "BKSCOPE=配置 + 凭据"
call :dlog "备份范围: 配置 + 凭据"
call :bk_add ".env"
call :bk_add "cordis.patch.yml"
call :bk_add "AGENTS.md"
call :bk_add "skills"
call :bk_add ".credentials.yaml"
call :bk_add "settings.yaml"
call :bk_end
if "!UPBKOK!"=="1" exit /b 0
exit /b 1


rem ------------------------------------------------------------------
rem  只备份配置 + 凭据 + 会话历史
rem ------------------------------------------------------------------


:bk_key2
echo.
echo   正在备份配置 + 凭据 + 会话历史 ...
call :bk_start
if not defined UPBK exit /b 1
set "BKSCOPE=配置 + 凭据 + 会话历史"
call :dlog "备份范围: 配置 + 凭据 + 会话历史"
call :bk_add ".env"
call :bk_add "cordis.patch.yml"
call :bk_add "AGENTS.md"
call :bk_add "skills"
call :bk_add ".credentials.yaml"
call :bk_add "settings.yaml"
call :bk_add "sessions"
call :bk_end
if "!UPBKOK!"=="1" exit /b 0
exit /b 1


rem ------------------------------------------------------------------
rem  备份子过程：新建一个备份目录
rem ------------------------------------------------------------------


:bk_start
set "UPBK="
set "UPBKOK=0"
set "BKFAIL=0"
set "BKPART=0"
set "BKMSG="
set "UPTS="
set "BKVOK=0"
set "BKBADN=0"
rem  ★ 先确认源目录真的存在 —— 不存在的话「备份成功」是骗人的：
rem     dir /b 扫不到东西 -> 一项都不拷 -> 照样打印「备份完成」，
rem     用户会以为自己的数据有备份。
if not exist "%DSH_HOME%\" (
    echo [DSH] !! DSH_HOME 不存在: "%DSH_HOME%"
    echo       先启动一次 dsh，或检查 DSH_HOME 环境变量。
    set "RC=1"
    call :dlog "DSH_HOME 不存在: %DSH_HOME%"
    exit /b 1
)
call :dlog "准备创建备份目录: %USERPROFILE%\.dsh-backup"

rem  ★ 备份目录放在 %USERPROFILE%\.dsh-backup\ 下面，**不放进 DSH_HOME 里面**。
rem     放里面的话，robocopy 的源(%DSH_HOME%)和目标(%DSH_HOME%\backup\xxx)就变成
rem     「目标在源里面」—— robocopy 判定成无限递归，直接以退出码 16 失败，
rem     整个备份必挂，而且 /XD 未必救得回来。
rem     update 流程里的 :up_backup 一直放在 DSH_HOME 外面，所以它没事。
rem     放到外面还有个好处：备份管理器本来就认 .dsh-backup 这个位置。
rem     先记下 mkdir 的错误码 —— 万一还是建不出来，日志里能直接看到原因。
set "BKMDERR=0"
if not exist "%USERPROFILE%\.dsh-backup\" (
    mkdir "%USERPROFILE%\.dsh-backup" >nul 2>&1
    set "BKMDERR=!errorlevel!"
)
if not exist "%USERPROFILE%\.dsh-backup\" (
    echo [DSH] !! 无法创建备份根目录: "%USERPROFILE%\.dsh-backup"
    echo       mkdir 错误码: !BKMDERR!
    echo       手工确认一下: dir "%USERPROFILE%\.dsh-backup"
    set "RC=1"
    call :dlog "备份根目录建不出来: %USERPROFILE%\.dsh-backup (mkdir 错误码 !BKMDERR!)"
    exit /b 1
)

for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "UPTS=%%t"
if not defined UPTS set "UPTS=manual"
rem  %RANDOM% 是百分号展开、!UPTS! 是延迟展开，混在一行时顺序会错，
rem  目录名会变成「随机数+时间戳」。先取出来再拼，顺序才对。
set "BKRN=%RANDOM%"
set "UPBK=%USERPROFILE%\.dsh-backup\!UPTS!-!BKRN!"
mkdir "!UPBK!" >nul 2>&1
if not exist "!UPBK!\" (
    echo [DSH] !! 备份目录建不出来: !UPBK!
    set "RC=1"
    set "UPBK="
    exit /b 1
)
rem     备份里有明文凭据（.credentials.yaml / .env）——
rem     把 ACL 收到「当前用户 + SYSTEM 能读」，别继承可能更宽的权限。
icacls "!UPBK!" /inheritance:r /grant:r "%USERDOMAIN%\%USERNAME%:F" /grant:r "SYSTEM:F" >nul 2>&1
call :dlog "备份目录: !UPBK!"
echo       备份目录: !UPBK!
exit /b 0


rem ------------------------------------------------------------------
rem  备份子过程：把一个路径加进当前备份
rem ------------------------------------------------------------------


:bk_add
rem  %1 = 相对 DSH_HOME 的路径（DSH_HOME 下的目录，或根下的单个文件）
rem  统一镜像到 <UPBK>\dsh-home\<%1> —— 三种备份范围的结构完全一致，
rem  回滚就永远只需要一条 robocopy，不用猜哪个标签目录对应哪个源路径。
rem  配置项是可选的：源文件/目录不存在时跳过，不中断整个备份。
call :path_exists "%DSH_HOME%\%~1"
if errorlevel 1 (
    call :dlog "  跳过（源不存在）: %~1"
    exit /b 0
)
if exist "%DSH_HOME%\%~1\" (
    rem     目录：整棵镜像。源是子目录、目标是备份目录，两边不在同一棵树上，
    rem     robocopy 才不会判成「目标在源里面」的无限递归。
    rem     ★ 这两行必须用延迟展开，不能用 %errorlevel% 和 %BKRC%。
    rem       cmd 解析一整个括号块时，%VAR% 形式在解析期就一次性展开了 ——
    rem       那一刻 robocopy 还没跑、!BKRC! 还没赋值。于是：
    rem       第一，%errorlevel% 展开成的是进块之前的旧退出码，不是 robocopy 的；
    rem       第二，%BKRC% 展开成空串，call :bk_robocopy_rc 收到空参数，
    rem       子过程里那句 set 会把 BKRC 清空，屏幕上就成了
    rem       「robocopy 退出码 」括号里空着的。
    rem       !errorlevel! 取运行期当前值，!BKRC! 同理。
    rem     ★ 长耗时操作必须持续有反馈（文档 D-38）：整段 >nul 2>&1 的话，
    rem       一个大目录能静默好几分钟，用户只会判定成「卡死」而不是「慢」。
    rem       现在保留 robocopy 的汇总行（去掉 /NJS），并打印起止时间。
    if /i "%~1"=="sessions" echo        （sessions 通常很大，可能要几分钟）
    if /i "%~1"=="profiles" echo        （profiles 里装着插件，可能要几分钟）
    echo        正在备份目录 %~1 ^(开始 !TIME!^) ...
    rem     /XJ = 不跟随 junction 指向的目录 —— 免得把一整棵无关的树拷进来
    rem     /TEE = 汇总行同时给屏幕和日志 —— 只写 /LOG+ 的话屏幕一条都没有。
    robocopy "%DSH_HOME%\%~1" "!UPBK!\dsh-home\%~1" /E /XJ /R:1 /W:1 /MT:8 /NFL /NDL /NJH /NP /TEE /LOG+:"!UPBK!\robocopy.log"
    set "BKRC=!errorlevel!"
    call :bk_robocopy_rc !BKRC!
    call :dlog "  目录 %~1 -> robocopy 退出码 !BKRC!"
    echo        完成 %~1 ^(robocopy 退出码 !BKRC!，结束 !TIME!^)
) else (
    rem     根下的单个文件：用 copy，不用 robocopy ——
    rem     robocopy 拿 DSH_HOME 当源、备份目录当目标的话，
    rem     目标在源里面，会被判成无限递归直接失败。
    if not exist "!UPBK!\dsh-home\" mkdir "!UPBK!\dsh-home" >nul 2>&1
    echo        正在备份文件 %~1 ...
    copy /y "%DSH_HOME%\%~1" "!UPBK!\dsh-home\" >nul 2>&1
    if errorlevel 1 set "BKPART=1"
    echo        完成 %~1
)
rem  拷完立刻验货：判据是「东西在不在」，不是 robocopy 的退出码。
rem  （原脚本 :bk_end 的注释里就是这么写的 ——「真正的判据是文件在不在」——
rem    但代码只对 备份说明.txt 用上了，真正拷的内容反而靠退出码判成败。）
call :bk_verify "%~1"
exit /b 0
:bk_verify
rem  验货：判据是「东西在不在」，不是 robocopy 的退出码。
rem  %1 = 相对 DSH_HOME 的路径；源不存在就跳过，不算失败。
rem  出参：BKVOK 加一（备份到位）/ BKBADN 加一 并置 BKFAIL（没备份上）
call :path_exists "%DSH_HOME%\%~1"
if errorlevel 1 exit /b 0
if exist "%DSH_HOME%\%~1\" (
    if not exist "!UPBK!\dsh-home\%~1\" (
        set /a BKBADN+=1
        set "BKFAIL=1"
        call :dlog "  !! 目录没备份上: %~1"
    ) else (
        set /a BKVOK+=1
        call :dlog "  已备份目录: %~1"
    )
) else (
    if not exist "!UPBK!\dsh-home\%~1" (
        set /a BKBADN+=1
        set "BKFAIL=1"
        call :dlog "  !! 文件没备份上: %~1"
    ) else (
        set /a BKVOK+=1
        call :dlog "  已备份文件: %~1"
    )
)
exit /b 0
rem ------------------------------------------------------------------
rem  备份子过程：解读 robocopy 的退出码
rem    robocopy 的退出码是位标志：
rem      0 = 没有文件可拷（正常）      1 = 拷贝成功
rem      2 = 源里有多余文件            4 = 文件/目录不匹配
rem      8 = 有文件拷不了（通常是被别的进程占用，重试也没用）
rem     16 = 致命错误，整个复制没成
rem    8 只是「部分跳过」，不该把整个备份判死 —— dsh 正在跑的时候，
rem    日志和会话文件被占着是常态。只有 16 以上才是真失败。
rem ------------------------------------------------------------------
:bk_robocopy_rc
rem  %1 = robocopy 退出码。传空就原样返回 —— 绝不能把 BKRC 清成空，
rem  否则屏幕上又会变成「robocopy 退出码 」括号里空着的。
if "%~1"=="" exit /b 0
set "BKRC=%~1"
if not defined BKRC exit /b 0
if %BKRC% GEQ 16 (
    set "BKPART=1"
    set "BKMSG=robocopy 退出码 %BKRC%，可能有文件没拷上（已逐项验货，以验货结果为准）"
    call :dlog "  ! !BKMSG!"
    exit /b 0
)
if %BKRC% GEQ 8 (
    set "BKPART=1"
    set "BKMSG=有文件正被占用已跳过，robocopy 退出码 %BKRC%"
    call :dlog "  ! !BKMSG!"
)
exit /b 0


rem ------------------------------------------------------------------
rem  备份子过程：写说明 + 打印回滚命令
rem ------------------------------------------------------------------


:bk_end
if not defined UPBK exit /b
rem     写说明文件。注意：echo 不会重置 errorlevel，它继承上一条命令的值 ——
rem     而 robocopy 复制成功时返回的是 1（0=没复制，1=复制成功，8+ 才算失败），
rem     所以这里绝不能用 if errorlevel 1 判断，否则「备份成功」会被误判成失败。
rem     真正的判据是文件在不在：
rem     文件数统计整个备份目录 —— 根目录那几份副本（settings.yaml /
rem     .credentials.yaml / .env）也在内，之前只数 dsh-home\ 会少算。
rem     说明文件写在统计之后，免得把说明文件自己算进去。
set "BKFILES=0"
for /f %%n in ('dir /s /b "%UPBK%" 2^>nul ^| find /c /v ""') do set "BKFILES=%%n"
2>nul >"!UPBK!\备份说明.txt" echo dsh-panel.bat 备份
2>nul >>"!UPBK!\备份说明.txt" echo 时间: !UPTS!
2>nul >>"!UPBK!\备份说明.txt" echo DSH_HOME: %DSH_HOME%
2>nul >>"!UPBK!\备份说明.txt" echo 范围: !BKSCOPE!
if not exist "!UPBK!\备份说明.txt" set "BKFAIL=1"
call :dlog "备份文件数: !BKFILES!"
call :dlog "备份收尾: BKFAIL=!BKFAIL! BKPART=!BKPART! 验货成功=!BKVOK! 验货失败=!BKBADN! 目录=!UPBK!"
echo.
echo   验货: 成功 !BKVOK! 项 / 失败 !BKBADN! 项
echo   共备份 !BKFILES! 个文件
echo   注意: 备份里含明文凭据（.credentials.yaml / .env），请勿随意分享。
if "!BKFAIL!"=="1" (
    set "UPBKOK=0"
    set "RC=1"
    echo   [DSH] !! 备份失败，请检查目录: !UPBK!
    if defined BKMSG echo         !BKMSG!
) else (
    set "UPBKOK=1"
    echo   备份完成: !UPBK!
    if "!BKPART!"=="1" (
        echo   注意: !BKMSG!
        echo         被跳过的文件明细见 "!UPBK!\robocopy.log"
    )
    echo   回滚命令:
    echo     robocopy "!UPBK!\dsh-home" "%DSH_HOME%" /E /R:1 /W:1
)
if "!UPBKOK!"=="1" exit /b 0
exit /b 1
:start
echo.
if "!DSH_MISSING!"=="1" (
    echo [DSH] 找不到 dsh 命令。
    echo       请先执行:  npm install -g @deepseek-ai/dsh
    echo       然后重开一个 cmd 窗口再运行本脚本。
    set "RC=1"
    goto :after
)

if not exist "%LOG_DIR%\" mkdir "%LOG_DIR%" >nul 2>&1

rem --- 端口已被占用 = 已经在跑 ---
call :port_pid
if defined PORT_PID (
    call :is_dsh_pid
    if "!IS_DSH_PID!"=="1" (
        echo [DSH] dsh 已在运行 ^(PID !PORT_PID!^)，跳过启动。
        echo       要重启请选菜单 [4] 重启。
        goto :open
    ) else (
        echo [DSH] !! 端口 %PORT% 被其他程序占用 ^(PID !PORT_PID!^)，为避免误杀已取消启动。
        set "RC=1"
        goto :after
    )
)

goto :launch
rem ===================================================================
rem  重启：停掉旧实例 -> 等端口释放 -> 拉起新实例
rem ===================================================================




:restart
echo.
if "!DSH_MISSING!"=="1" (
    echo [DSH] 找不到 dsh 命令。
    echo       请先执行:  npm install -g @deepseek-ai/dsh
    set "RC=1"
    goto :after
)

if not exist "%LOG_DIR%\" mkdir "%LOG_DIR%" >nul 2>&1

rem --- 1. 停掉旧实例 ---
call :port_pid
if not "!PORT_PID!"=="" (
    echo [DSH] 正在停止旧实例 ^(PID !PORT_PID!^) ...
) else (
    echo [DSH] 当前没有运行中的实例，直接启动。
)
call :do_stop
if not "!KILLFAIL!"=="" (
    echo.
    if "!KILLREASON!"=="NOT_DSH" (
        echo [DSH] !! PID !KILLFAIL! 不是可确认的 dsh 进程，为避免误杀其他程序，未执行结束操作。
    ) else (
        echo [DSH] !! 没能结束 dsh PID !KILLFAIL!，请检查权限或进程状态。
    )
    set "RC=1"
    goto :after
)

rem --- 2. 等端口真正释放，否则新实例会 EADDRINUSE ---
echo [DSH] 等待端口 %PORT% 释放 ...
call :wait_port_free
call :port_pid
if not "!PORT_PID!"=="" (
    echo [DSH] 端口 %PORT% 仍被占用 ^(PID !PORT_PID!^)。
    echo       可以换个端口：把脚本里 set "PORT=3080" 改成别的值。
    set "RC=1"
    goto :after
)
echo [DSH] 端口已释放。
rem ===================================================================
rem  真正拉起（start / restart 共用）
rem ===================================================================




:launch
rem --- 清空旧日志（避免捞到上一轮的过期 token）---
if exist "%LOG%" del /f /q "%LOG%" >nul 2>&1

rem --- 生成 VBS，用 wscript 以 SW_HIDE 方式拉起 ---
rem     窗口样式 0 = 完全隐藏，不会在任务栏/桌面上出现任何 cmd 窗口
2>nul >"%VBS%" echo CreateObject("WScript.Shell").Run "cmd /c call " ^& Chr(34) ^& "%~f0" ^& Chr(34) ^& " __run__", 0, False

where wscript.exe >nul 2>&1
if errorlevel 1 (
    echo [DSH] 找不到 wscript.exe，改用 PowerShell 兜底 ...
    powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath $env:DSH_SCRIPT -ArgumentList '__run__' -WindowStyle Hidden"
) else (
    wscript.exe "%VBS%" //Nologo
)

echo [DSH] 已通过隐藏窗口方式拉起，没有任何 cmd 窗口会出现。


:open
rem --- 等就绪，捞带 token 的启动地址 ---
echo [DSH] 等待服务就绪 ...
set "LASTURL="
for /l %%i in (1,1,60) do (
    if not defined LASTURL (
        call :get_url
        if not defined LASTURL timeout /t 1 /nobreak >nul 2>&1 || ping -n 2 127.0.0.1 >nul 2>&1
    )
)

echo.
if defined LASTURL (
    call :port_pid
    if defined PORT_PID 2>nul > "%DSHPIDFILE%" echo !PORT_PID!
    echo [DSH] 启动地址（带一次性 token，本次启动后用它打开一次）：
    echo     !LASTURL!
    echo.
    start "" "!LASTURL!"
    echo [DSH] 已在浏览器打开。
    echo       换算完成后，30 天内直接开 http://127.0.0.1:%PORT% 也能进。
    echo [DSH] 关掉本窗口 / 关掉浏览器，都不影响 dsh 继续跑。
    echo [DSH] 首次使用请在 Web UI 里「选择工作区」，没选之前会话输入框不可用。
) else (
    echo [DSH] 没抓到带 token 的地址，可能是这几种情况：
    echo        1^) 端口被别的程序占了 ^(不是 dsh 在跑^)
    echo        2^) dsh 启动失败，看日志：选菜单 [8]
    echo        3^) dsh 0.1.1 及更早版本无鉴权，直接开 http://127.0.0.1:%PORT%
    echo.
    echo [DSH] 日志最后 30 行：
    powershell -NoProfile -Command "Get-Content -LiteralPath $env:LOG -Tail 30 -Encoding UTF8 -EA SilentlyContinue"
    set "RC=1"
)
goto :after
rem ===================================================================
rem  停止
rem ===================================================================




:stop
call :port_pid
if "!PORT_PID!"=="" (
    echo [DSH] 端口 %PORT% 上没有监听进程，DSH Web 本来就没在跑。
    goto :after
)
echo [DSH] 正在停止监听 %PORT% 的进程 PID=!PORT_PID! ...
call :do_stop
if not "!KILLFAIL!"=="" (
    if "!KILLREASON!"=="NOT_DSH" (
        echo [DSH] !! PID !KILLFAIL! 不是可确认的 dsh 进程，为避免误杀其他程序，未执行结束操作。
    ) else (
        echo [DSH] !! 没能结束 dsh PID !KILLFAIL!，可能需要更高权限或进程已退出。
    )
    set "RC=1"
    goto :after
)
call :wait_port_free
call :port_pid
if "!PORT_PID!"=="" (
    echo [DSH] 已停止，端口 %PORT% 已释放。
    set "RC=0"
) else (
    echo [DSH] 停止失败，端口 %PORT% 仍被占用 ^(PID !PORT_PID!^)。
    set "RC=1"
)
goto :after
rem ===================================================================
rem  状态
rem  退出码: 0 = 运行中, 1 = 未运行
rem ===================================================================




:status
call :port_pid
if defined PORT_PID (
    call :is_dsh_pid
    if "!IS_DSH_PID!"=="1" (
        echo [DSH] 运行中 ^(PID !PORT_PID!^)
        echo [DSH] 地址 http://127.0.0.1:%PORT%
        set "RC=0"
    ) else (
        echo [DSH] 未运行；但端口 %PORT% 被其他程序占用 ^(PID !PORT_PID!^)。
        set "RC=1"
    )
) else (
    echo [DSH] 未运行。
    set "RC=1"
)
if exist "%AUTOVBS%" (
    echo [DSH] 登录自启: 已开启 ^(启动文件夹 %AUTOVBS^)
) else (
    echo [DSH] 登录自启: 未开启
)
if "!IS_ADMIN!"=="1" (
    echo [DSH] 当前权限 : 管理员 ^(本脚本不需要提权也能用^)
) else (
    echo [DSH] 当前权限 : 普通用户 ^(正常^)
)
if not defined PORT_PID goto :after
if not "!IS_DSH_PID!"=="1" goto :after
set "LASTURL="
call :get_url
if defined LASTURL echo [DSH] 启动地址 : !LASTURL!
goto :after
rem ===================================================================
rem  取启动地址 —— 机器可读
rem  stdout 只有 URL 一行，退出码 0 = 有，1 = 无
rem  （不进 :after，因为要保证 stdout 干净）
rem ===================================================================




:url
call :port_pid
if not defined PORT_PID (call :cleanup & exit /b 1)
call :is_dsh_pid
if not "!IS_DSH_PID!"=="1" (call :cleanup & exit /b 1)
set "LASTURL="
call :get_url
if not defined LASTURL (call :cleanup & exit /b 1)
echo !LASTURL!
call :cleanup
exit /b 0
rem ===================================================================
rem  取进程 PID —— 机器可读
rem  stdout 只有 PID 一行，退出码 0 = 在跑, 1 = 没跑
rem ===================================================================




:pid
call :port_pid
if not defined PORT_PID (call :cleanup & exit /b 1)
call :is_dsh_pid
if not "!IS_DSH_PID!"=="1" (call :cleanup & exit /b 1)
echo !PORT_PID!
call :cleanup
exit /b 0
rem ===================================================================
rem  等待服务就绪 —— 给脚本轮询用
rem  用法: dsh-panel.bat wait [秒数，默认 60]
rem  退出码 0 = 已就绪, 1 = 超时
rem ===================================================================




:wait
set "WAITMAX=%~2"
if not defined WAITMAX set "WAITMAX=60"
set "WAITRC=1"
for /l %%i in (1,1,!WAITMAX!) do (
    call :port_pid
    if defined PORT_PID (
        call :is_dsh_pid
        if "!IS_DSH_PID!"=="1" (set "WAITRC=0") else (set "WAITRC=1")
        goto :wait_done
    )
    timeout /t 1 /nobreak >nul 2>&1 || ping -n 2 127.0.0.1 >nul 2>&1
)
:wait_done
call :cleanup
exit /b %WAITRC%
rem ===================================================================
rem  日志
rem ===================================================================




:log
if exist "%LOG%" (
    powershell -NoProfile -Command "Get-Content -LiteralPath $env:LOG -Tail 60 -Encoding UTF8"
) else (
    echo 日志不存在: %LOG%
)
goto :after


rem ===================================================================
rem  查看已安装的插件
rem  插件都装在 profile 目录里：
rem    $DSH_HOME/profiles/<profile>/package.json
rem      dependencies         -> 额外装的插件（可卸载）
rem      dsh.profile.bundles  -> 组合层（部分为内置，不该手动删）
rem ===================================================================




:plugins
echo.
echo  ---------------- 已安装插件 ----------------
echo  profile : %PROFILE%
echo  目录    : %PROFDIR%
echo.
if not exist "%PROFDIR%\package.json" (
    echo [DSH] 还没找到 profile 目录，先启动一次 dsh 就会自动创建。
    goto :after
)
echo  [组合层 bundles]
rem     ★ 取数要走「不抛异常 + 有兜底文案」的路 —— 原来那两句直接取属性，
rem       属性不存在时 PowerShell 抛 PropertyNotFound，stderr 被吞掉，
rem       屏幕上只剩一片空白，用户分不清是「没插件」还是「取数失败」。
rem     输出先落临时文件再读，别让内容直接进 for /f 的命令行（会被二次解析）。
set "PLB=%TMPD%\plugins-bundles.txt"
2>nul >"%PLB%" powershell -NoProfile -Command "$p=Join-Path $env:PROFDIR 'package.json'; $j=$null; if(Test-Path -LiteralPath $p){ $j=Get-Content -LiteralPath $p -Raw -EA SilentlyContinue | ConvertFrom-Json -EA SilentlyContinue }; if($j -and $j.PSObject.Properties['dsh'] -and $j.dsh.PSObject.Properties['profile'] -and $j.dsh.profile.PSObject.Properties['bundles'] -and $j.dsh.profile.bundles){ $j.dsh.profile.bundles | ForEach-Object { [string]$_ } } else { '（没有）' }"
set "PLBN=0"
for /f "usebackq delims=" %%b in (`type "%PLB%"`) do (
    set /a PLBN+=1
    echo      %%b
)
if "!PLBN!"=="0" echo      （读取失败 —— profile 可能还没建好，或 dsh 还没跑过）
echo.
echo  [额外插件 dependencies · 可用 remove 卸载]
set "PLD=%TMPD%\plugins-deps.txt"
2>nul >"%PLD%" powershell -NoProfile -Command "$d=$env:PROFDIR; $j=$null; $pj=Join-Path $d 'package.json'; if(Test-Path -LiteralPath $pj){ $j=Get-Content -LiteralPath $pj -Raw -EA SilentlyContinue | ConvertFrom-Json -EA SilentlyContinue }; $o=@(); if($j -and $j.PSObject.Properties['dependencies'] -and $j.dependencies){ foreach($pr in $j.dependencies.PSObject.Properties){ $p=Join-Path (Join-Path (Join-Path $d 'node_modules') $pr.Name) 'package.json'; $v='(未安装)'; if(Test-Path -LiteralPath $p){ $v=(Get-Content -LiteralPath $p -Raw -EA SilentlyContinue | ConvertFrom-Json -EA SilentlyContinue).version }; $o+=('      '+$pr.Name+'   '+[string]$v) } }; if($o.Count -eq 0){ '（没有）' } else { $o }"
set "PLDN=0"
for /f "usebackq delims=" %%p in (`type "%PLD%"`) do (
    set /a PLDN+=1
    echo %%p
)
if "!PLDN!"=="0" echo      （读取失败 —— profile 可能还没建好，或 dsh 还没跑过）
echo.
echo  提示:
echo    - 想卸载:  "%SCRIPT%" remove ^<包名^>   （或选菜单 [15]）
echo    - 上面只列了 profile 自己的 manifest。官方配置树还会叠加两层：
echo      profile 里的 cordis.patch.yml，以及 \%DSH_HOME%\cordis.patch.yml
echo      这两层里的插件不在上面列出，要删得手工改这两个文件。
echo    - 内置的 @deepseek-ai/dsh-base / dsh-panel-app 属于框架本体，别删
echo.
echo  官方配置树 ^(dsh --profile %PROFILE% --dump-config^):
rem     ★ 绝不能同步 call "%DSH_CMD%" —— dsh 是长驻进程，
rem       这个参数不被它支持时，它会退化成「启动完整 harness 然后一直挂着」，
rem       面板就永久阻塞（用户报障：菜单 [09] 看完插件后再也不返回）。
rem       改成子进程 + 硬超时；参数不支持也只是超时退出，不会挂住面板。
if not "!DSH_MISSING!"=="1" (
    set "DSHCMD=--profile %PROFILE% --dump-config"
    call :run_dsh 15000
)
goto :after


rem ===================================================================
rem  子过程：跑一条 dsh 命令（带硬超时 + 强杀整棵进程树）
rem    入参 : %1 = 超时毫秒；命令本体写在 DSHCMD 里
rem    出参 : RDHRC = 退出码（124 = 超时被强杀）；输出打在屏幕上
rem  ★ 为什么不能直接 call "%DSH_CMD%"：
rem    dsh 是**长驻进程**（:run 就靠它当服务宿主）。参数不被它支持时，
rem    它会退化成「启动完整 harness 然后一直挂着」—— 面板永久阻塞。
rem    这个模式脚本里已经有了（:tg_npm），这里抽出来复用。
rem ===================================================================


:run_dsh
set "RDHRC=0"
if "!DSH_MISSING!"=="1" exit /b 1
rem     ★ 命令为空绝不能跑 —— dsh 收到空参数会当成「启动服务」，
rem       那就是一个长驻进程，必须挡住。
if not defined DSHCMD exit /b 1
set "RDHMS=%~1"
set "RDHOUT=%TMPD%\dsh-out.txt"
set "RDHERR=%TMPD%\dsh-err.txt"
set "RDHSCRIPT=%TMPD%\dsh-run.bat"
2>nul >"%RDHOUT%" type nul
2>nul >"%RDHERR%" type nul
rem     把命令写进临时 bat，再让子 cmd 跑 —— 直接拼命令行要跟三层引号打架。
rem     ★ 重定向也写在 bat 里（**不用** Start-Process 的 -RedirectStandardOutput）：
rem       那样是 PowerShell 自己一边读一边转存，WaitForExit 返回时文件可能还没写完，
rem       会出现「退出码 0、输出却是空的」；而且管道一旦被后台进程攥住不放开，
rem       Start-Process 根本不返回，WaitForExit 的硬超时也就形同虚设。
rem       让子进程自己写文件，这两个坑一起消失。
2>nul >"%RDHSCRIPT%" echo @echo off
2>nul >>"%RDHSCRIPT%" echo call "%DSH_CMD%" !DSHCMD! ^> "%RDHOUT%" 2^> "%RDHERR%"
rem     起子进程，等它自己结束；超时就 taskkill 强杀整棵进程树。
rem     ★ /c 后面那个路径要套**两对**引号（cmd 的老规矩）：
rem       路径里带空格时只套一对，cmd 会先剥引号再按空格切开，命令根本起不来。
powershell -NoProfile -Command "$q=[string][char]34; $p=Start-Process -FilePath $env:ComSpec -ArgumentList '/c',($q+$env:RDHSCRIPT+$q+$q) -NoNewWindow -PassThru; if(-not $p.WaitForExit([int]$env:RDHMS)){ taskkill /PID $p.Id /T /F | Out-Null; exit 124 }; exit $p.ExitCode" >nul 2>&1 < nul
set "RDHRC=%errorlevel%"
if exist "%RDHOUT%" type "%RDHOUT%"
if not "%RDHRC%"=="0" if exist "%RDHERR%" type "%RDHERR%"
if "%RDHRC%"=="124" (
    echo [DSH] !! dsh 命令超过 !RDHMS! 毫秒还没结束，已强制结束。
    echo     （多半是这个 dsh 版本不支持该参数 —— 不影响其它功能）
)
exit /b %RDHRC%
rem ===================================================================
rem  资源占用 —— 看 dsh 进程本身吃多少
rem ===================================================================




:usage
call :port_pid
if not defined PORT_PID (
    echo [DSH] 服务没在跑，先启动。
    goto :after
)
call :is_dsh_pid
if not "!IS_DSH_PID!"=="1" (
    echo [DSH] 端口 %PORT% 被其他程序占用，不显示其资源信息。
    set "RC=1"
    goto :after
)
echo.
echo  ---------------- 资源占用 ----------------
powershell -NoProfile -Command "$p=Get-Process -Id !PORT_PID! -EA SilentlyContinue; if($p){ '  PID          : ' + $p.Id; '  内存(工作集) : ' + [math]::Round($p.WorkingSet64/1MB,1) + ' MB'; '  内存(私有)   : ' + [math]::Round($p.PrivateMemorySize64/1MB,1) + ' MB'; '  累计 CPU    : ' + [math]::Round($p.CPU,1) + ' 秒'; '  线程数       : ' + $p.Threads.Count; '  句柄数       : ' + $p.HandleCount } else { '  进程不存在' }" 2>nul
echo  磁盘占用:
set "DSH_DATA_DIR=%DSH_HOME%"
powershell -NoProfile -Command "$r=$env:DSH_DATA_DIR; $a=(Get-ChildItem $r -Recurse -File -EA SilentlyContinue | Measure-Object Length -Sum); $s=(Get-ChildItem (Join-Path $r 'sessions') -Recurse -File -EA SilentlyContinue | Measure-Object Length -Sum); '    DSH_HOME 总计 : ' + [math]::Round($a.Sum/1MB,1) + ' MB  (' + $a.Count + ' 个文件)'; '    其中会话   : ' + [math]::Round($s.Sum/1MB,1) + ' MB'" 2>nul
echo  -----------------------------------------------
goto :after


rem ===================================================================
rem  登录自启 —— 走「启动文件夹」，纯用户级，不需要管理员
rem  （不用 schtasks，那个创建任务本身就要管理员权限）
rem ===================================================================




:autostart
if not exist "%STARTUP%\" mkdir "%STARTUP%" >nul 2>&1
rem     写之前先删掉旧的 —— 光看 exist 不算数，
rem     旧文件还在的话，这次写失败也会显示「已开启」。
del /f /q "%AUTOVBS%" >nul 2>&1
2>nul >"%AUTOVBS%" echo CreateObject("WScript.Shell").Run "cmd /c call " ^& Chr(34) ^& "%~f0" ^& Chr(34) ^& " start", 0, False
rem     再校验内容里确实有启动片段，才算写成功。
findstr /i /c:"WScript.Shell" "%AUTOVBS%" >nul 2>&1
if not errorlevel 1 (
    echo [DSH] 登录自启已开启: %AUTOVBS%
    echo       以后每次登录 Windows 会自动在后台拉起 dsh（无窗口）。
    echo       取消: 选菜单 [12]
    set "RC=0"
) else (
    echo [DSH] 写入自启文件失败，请检查 %STARTUP% 是否可写。
    set "RC=1"
)
goto :after
rem ===================================================================
rem  取消登录自启
rem ===================================================================




:noautostart
if exist "%AUTOVBS%" (
    del /f /q "%AUTOVBS%" >nul 2>&1
    echo [DSH] 已取消登录自启。
) else (
    echo [DSH] 没有找到自启文件，本来就没开。
)
goto :after
rem ===================================================================
rem  更新 dsh
rem  用法: dsh-panel.bat update [next|latest|<具体版本>]
rem
rem  这么设计的几个原因:
rem    1. dsh 是 developer preview，跨版本会把会话日志改写成新格式(V3)，
rem       而新格式无法被旧版读回 -> 更新前必须备份
rem    2. npm 的 latest 标签故意落后于 next，"要最新"其实要用 next
rem    3. 更新时服务在跑会读到半新半旧的模块 -> 先停后装再起
rem    4. 记下旧版本号，出问题一条命令就能回滚
rem ===================================================================




:update
echo.
echo  ==================== 更新 dsh ====================
set "UPCH="
if not "%~2"=="" set "UPCH=%~2"

rem ---------- 1/6 版本信息 ----------
echo.
echo [1/6] 读取版本信息 ...
call :dlog "--- 1/6 版本信息 ---"
call :up_version
call :dlog "CURVER=!CURVER!  VEROK=!VEROK!  VERPATH=!VERPATH!"
set "OLDVER="
if not "!CURVER!"=="" set "OLDVER=!CURVER!"
if "!OLDVER!"=="" (
    echo       当前版本 : 读不到 ^(dsh 装在非标准位置，或者还没装^)
) else (
    echo       当前版本 : !OLDVER!
)
set "NODEVER="
for /f "delims=" %%v in ('node --version 2^>nul') do set "NODEVER=%%v"
if not defined NODEVER (
    echo       !! 找不到 node，请先装 Node.js
    set "RC=1"
    goto :after
)
set "NODEREQ="
for /f "delims=" %%e in ('npm view @deepseek-ai/dsh engines.node --fetch-timeout=15000 --fetch-retries=0 2^>nul') do set "NODEREQ=%%e"
echo       Node 版本: !NODEVER!
rem     装之前先查环境 —— 不满足就先问用户要不要升级环境，别等装完才失败
call :u_precheck_env
if defined NODEMIN echo       dsh 要求  : Node !NODEMIN! 以上
if "!NODEOLD!"=="1" call :u_ask_env
if "!UPENVOK!"=="0" (
    set "RC=1"
    goto :after
)

rem ---------- 2/6 选渠道 ----------
echo [2/6] 查询可更新版本 ...
call :dlog "--- 2/6 选渠道 ---"
call :pick_channel
call :dlog "UPCH=!UPCH!  PICKOK=!PICKOK!  PICKCANCEL=!PICKCANCEL!"
if "!PICKCANCEL!"=="1" (
    echo.
    echo [DSH] 已取消更新，什么都没动。
    set "RC=0"
    goto :after
)
if "!PICKOK!"=="0" (
    set "RC=1"
    goto :after
)
echo.
echo       目标     : @deepseek-ai/dsh@!UPCH!
echo.
rem     到现在为止一个字节都还没动 —— 趁这会儿给个反悔的机会
set "UIN="
set /p "UIN=     确认按这个渠道更新吗?（回车/Y = 继续，其它键 = 取消）: "
if "!UIN!"=="" goto :up_confirm_ok
if /i "!UIN!"=="Y" goto :up_confirm_ok
echo.
echo [DSH] 已取消更新，什么都没动。
set "RC=0"
goto :after
:up_confirm_ok
echo.
echo.

rem ---------- 3/6 备份（必须）----------
echo [3/6] 备份 ~/.dsh （会话日志格式会变，官方要求更新前先备份）...
call :dlog "--- 3/6 备份 ---"
call :dlog "备份目标: !UPBK!"
call :up_backup
call :dlog "备份结束: UPBKOK=!UPBKOK!  UPBK=!UPBK!"
if "!UPBKOK!"=="0" (
    echo [DSH] !! 备份失败，为安全起见中止更新。
    echo       确认 %DSH_HOME% 存在且可写后再试。
    set "RC=1"
    goto :after
)

rem ---------- 4/6 停服 ----------
call :dlog "--- 4/6 停服 ---"
call :port_pid
set "WASRUNNING=0"
if not "!PORT_PID!"=="" (
    echo [4/6] 停止运行中的实例 ^(PID !PORT_PID!^) ...
    call :do_stop
    if not "!KILLFAIL!"=="" (
        echo [DSH] !! 无法安全停止 PID !KILLFAIL!，取消更新。
        set "RC=1"
        goto :after
    )
    call :wait_port_free
    call :port_pid
    if defined PORT_PID (
        echo [DSH] !! 端口 %PORT% 仍被占用 ^(PID !PORT_PID!^)，取消更新。
        set "RC=1"
        goto :after
    )
    set "WASRUNNING=1"
) else (
    echo [4/6] 当前没有运行中的实例 ...
)

rem ---------- 5/6 安装 ----------
call :dlog "--- 5/6 安装 ---"
call :dlog "安装目标: @deepseek-ai/dsh@!UPCH!  PMGR=!PMGR!  UNODE=!UNODE!"
call :u_install
call :dlog "安装结束: UPDONE=!UPDONE!  errorlevel=%errorlevel%"
call :dlogcat "%UPLOG%"
if "!UPDONE!"=="1" goto :u_install_ok

rem ---------- 失败诊断 + 让用户决定要不要自修复 ----------
call :u_diagnose
call :dlog "诊断结果: UPDIAG=!UPDIAG!  UPFIX=!UPFIX!  UPHINT=!UPHINT!"
call :u_show_error
set "UPTRIES=0"
rem     必须走 :u_try_fix —— 直接落到 :u_after_install 会把失败的更新
rem     当成成功的更新报出去（RC 还留在 0），整条自动修复链也成了死代码。
goto :u_try_fix


:u_install
rem  执行安装，输出抓到日志文件里 —— 直接打在屏幕上会被前面的
rem  备份/停服输出冲掉，用户就看不到真正的原因了
set "UPDONE=0"
set "UNPMJS="
set "UPLOG=%TMPD%\npm-install.log"
echo       正在安装 @deepseek-ai/dsh@!UPCH! ...
call :u_run_install
if errorlevel 1 exit /b 1
set "UPDONE=1"
rem     npm 11 起，依赖的安装脚本默认不跑 —— koffi 这类原生包靠 install
rem     脚本把原生库准备好，拦掉等于没装。装完查一下，被拦了就问用户。
call :u_scripts_check
exit /b


:u_run_install
rem  真正执行安装的子过程
rem  入参 : %1 = 额外的 npm 参数（可为空），例如 --allow-scripts=xxx
rem  出参 : 安装输出在 %UPLOG% 里，errorlevel 反映成败
rem  关键：这里不用 call npm —— 直接调 PATH 里的 npm 命令，
rem  刚升完 Node 时它可能还是解析到旧的那份（cmd 会记住命令的查找结果）。
rem  所以改用新版 node.exe 的绝对路径直接跑 npm-cli.js，
rem  这样装的动作一定跑在新版 Node 上。
set "UEXTRA=%~1"
set "UNPMJS="
rem     找 npm-cli.js 的活儿必须挪到子过程里 ——
rem     在这个括号块里 UROOT 是解析期展开的，而它是上一行才 set 的，
rem     解析期它还是空的，重定向就落到空文件名上，
rem     npm root 的输出根本落不了盘，后面 type 也找不到文件，整段等于白跑，
rem     而且它不报错，很难发现。
if defined UNODE call :u_find_npmjs
if defined UNPMJS if exist "!UNPMJS!" (
    call "!UNODE!" "!UNPMJS!" install -g --engine-strict --fetch-timeout=120000 --fetch-retries=1 !UEXTRA! @deepseek-ai/dsh@!UPCH! > "%UPLOG%" 2>&1
    if errorlevel 1 (
rem         显式路径这条走不通（npm-cli.js 太旧之类），退回 PATH 里的 npm 再试一次 ——
rem         至少跟以前的行为一致，不会凭空多出一个失败点。
        call npm install -g --engine-strict --fetch-timeout=120000 --fetch-retries=1 !UEXTRA! @deepseek-ai/dsh@!UPCH! > "%UPLOG%" 2>&1
    )
    exit /b
)
if "!PMGR!"=="pnpm" (
    call pnpm add -g @deepseek-ai/dsh@!UPCH! > "%UPLOG%" 2>&1
) else (
    call npm install -g --engine-strict --fetch-timeout=120000 --fetch-retries=1 !UEXTRA! @deepseek-ai/dsh@!UPCH! > "%UPLOG%" 2>&1
)
exit /b



rem ------------------------------------------------------------------
rem  找 npm-cli.js 的绝对路径，结果放进 UNPMJS
rem  单独成过程，不放在括号块里 —— 块内的百分号变量是解析期展开的，
rem  那时 UROOT 还没赋值，重定向会落到空文件名上。
rem ------------------------------------------------------------------
:u_find_npmjs
set "UROOT=%TMPD%\npmroot.txt"
call npm root -g > "%UROOT%" 2>&1
for /f "usebackq delims=" %%r in (`type "%UROOT%"`) do (
    if not defined UNPMJS set "UNPMJS=%%r\npm\bin\npm-cli.js"
)
exit /b 0

:u_scripts_check
rem  npm 11 起，依赖的安装脚本默认不跑。koffi 这类原生包的 install 脚本
rem  正是用来把原生库准备好（下载或编译）的，拦掉等于没装 ——
rem  dsh 装上了，相关功能却用不了。
rem  被拦的包列表直接取 npm 自己给的建议（它会把命令原样打出来），
rem  这样以后版本变了也不用改脚本。
set "UPSCRIPTS="
set "UPSFILE=%TMPD%\scripts.txt"
if not exist "%UPLOG%" exit /b
node -e "var fs=require('fs');var s='';try{s=fs.readFileSync(process.argv[1],'utf8')}catch(e){process.exit(2)}var m=s.match(/--allow-scripts=([A-Za-z0-9@\/_\-.,]+)/);console.log(m?m[1]:'')" "%UPLOG%" > "%UPSFILE%" 2>&1
for /f "usebackq delims=" %%s in (`type "%UPSFILE%"`) do set "UPSCRIPTS=%%s"
if not defined UPSCRIPTS exit /b
call :dlog "npm 拦下了安装脚本: !UPSCRIPTS!"
echo.
echo [DSH] !! npm 拦下了这几个包的安装脚本:
echo        !UPSCRIPTS!
echo        里面的原生包（koffi 等）靠安装脚本把原生库准备好，
echo        拦掉的话 dsh 装上了，相关功能却用不了。
set "UPSANS="
set /p "UPSANS=     要带 --allow-scripts 重新装一遍吗?（y/N）: "
if /i not "!UPSANS!"=="y" exit /b
echo.
echo       正在重新安装 ^(这次会跑安装脚本，要几分钟^) ...
call :u_run_install "--allow-scripts=!UPSCRIPTS!"
if errorlevel 1 (
    echo [DSH] !! 带 --allow-scripts 重装失败，完整输出在 "%UPLOG%"
    exit /b
)
call :dlog "带 --allow-scripts 重装完成"
exit /b


:u_show_log_tail
rem  打印安装日志的最后 15 行（完整日志在 %UPLOG%）
if not exist "%UPLOG%" exit /b
echo.
echo       ---- npm 输出（最后 15 行，完整日志在 "%UPLOG%"）----
for /f "usebackq delims=" %%l in (`powershell -NoProfile -Command "Get-Content -LiteralPath $env:UPLOG -Tail 15 -Encoding UTF8 -EA SilentlyContinue"`) do (
    <nul set /p "=       %%l"
    echo.
)
exit /b




:u_nvm_find_target
rem  算出一个「能装、且满足 engines 要求」的目标版本。
rem  取的是 engines 允许的范围里最大的那个（通常就是最新 LTS），
rem  而不是刚好卡线的最低要求 —— 升一次到位，免得 dsh 下次把要求一抬又得升。
rem  用 node 解析 nvm 的输出：不同 nvm 版本的输出格式不完全一样，
rem  不去赌「LTS:」那一行长什么样，直接把版本号全提出来挑。
rem  engines 区间从环境变量 NODEREQ 读 —— 里面带 > 号（比如 >=24.9.0），
rem  绝对不能放进命令行，否则 cmd 会当重定向。
rem  出参 : NODETARGET
set "NODETARGET="
if not defined NODEMIN exit /b
set "NVMLOG=%TMPD%\nvmavail.txt"
set "NVTMP=%TMPD%\nvmtarget.txt"
set "NVERR=%TMPD%\nvmtarget.err"
"%NVM_HOME%\nvm.exe" list available > "%NVMLOG%" 2>&1
node -e "var fs=require('fs');var req=typeof process.env.NODEREQ==='string'?process.env.NODEREQ:'';var alts=req.split('||');var cons=[];for(var a=0;a<alts.length;a++){var s=alts[a].trim();var m=s.match(/(\d+)\.(\d+)\.(\d+)/);if(m===null)continue;cons.push({min:[+m[1],+m[2],+m[3]],caret:s.indexOf('^')>=0});}var txt='';try{txt=fs.readFileSync(process.argv[1],'utf8')}catch(e){txt=''}var t=txt.match(/v(\d+\.\d+\.\d+)/g);if(t===null)t=[];var b=null;for(var i=0;i<t.length;i++){var p=t[i].slice(1).split('.').map(Number);var ok=false;for(var c=0;c<cons.length;c++){var q=cons[c].min;var ge=(p[0]>q[0])||(p[0]===q[0]&&((p[1]>q[1])||(p[1]===q[1]&&p[2]>=q[2])));if(ge===false)continue;if(cons[c].caret===true&&(p[0]===q[0]?false:true))continue;ok=true;}if(ok===true&&(b===null||p[0]>b[0]||(p[0]===b[0]&&((p[1]>b[1])||(p[1]===b[1]&&p[2]>b[2])))))b=p;}console.log(b===null?'':b.join('.'))" "%NVMLOG!" > "%NVTMP%" 2>"%NVERR%"
if errorlevel 1 (
    call :dlog "!! nvm 目标版本解析失败，node 的原始输出："
    call :dlogcat "%NVERR%"
    exit /b
)
rem     文件可能是空的（没挑出符合条件的版本）—— 别去 type 它，
rem     空文件会让 type 报「系统找不到指定的文件」，白白吓人。
findstr /r "." "%NVTMP%" >nul 2>&1
if errorlevel 1 exit /b
for /f "usebackq delims=" %%v in (`type "%NVTMP%"`) do set "NODETARGET=%%v"
if not defined NODETARGET set "NODETARGET=!NODEMIN!"
call :dlog "nvm 可用版本里挑中的目标: !NODETARGET! ^(最低要求 !NODEMIN!^)"
exit /b


:u_precheck_env
rem  装之前就比对 Node 版本 —— 用 npm 上发布包的 engines 里的最低版本号
rem  注意：NODEREQ 里带 > 号（比如 >=24.9.0），绝对不能直接放进命令或 echo，
rem        否则 cmd 会把它当重定向。所以最低版本号让 node 从环境变量里读。
set "NODEOLD=0"
set "NODEMIN="
if not defined NODEREQ exit /b
if not defined NODEVER exit /b
set "NODEMINF=%TMPD%\nodemini.txt"
node -p "process.env.NODEREQ.match(/[0-9]+[.][0-9]+[.][0-9]+/)[0]" > "%NODEMINF%" 2>&1
findstr /r "." "%NODEMINF%" >nul 2>&1
if errorlevel 1 (
    call :dlog "!! 取不到 engines 的最低版本号，node 的原始输出："
    call :dlogcat "%NODEMINF%"
    exit /b
)
for /f "usebackq delims=" %%v in (`type "%NODEMINF%"`) do set "NODEMIN=%%v"
if not defined NODEMIN (
    call :dlog "!! 取不到 engines 的最低版本号，node 的原始输出:"
    call :dlogcat "%NODEMINF%"
    exit /b
)
call :ver_cmp "!NODEVER!" "!NODEMIN!"
if "!VERREL!"=="newer" set "NODEOLD=1"
rem  nvm 用户顺便算出目标版本（最新 LTS）——
rem  nvm list available 要联网，没必要每次更新都等它；
rem  只有真要升级 Node 时才去查。
set "NODETARGET="
call :u_find_nvm
if "!NODEOLD!"=="1" if defined NVM_HOME if exist "%NVM_HOME%\nvm.exe" call :u_nvm_find_target
if not defined NODETARGET set "NODETARGET=!NODEMIN!"
call :dlog "环境预检: NODEVER=!NODEVER! NODEREQ=!NODEREQ! NODEMIN=!NODEMIN! NODEOLD=!NODEOLD! VERREL=!VERREL!"
if "!NODEOLD!"=="1" (
    call :dlog "目标 Node 版本: !NODETARGET!"
) else (
    call :dlog "Node 版本已满足要求，无需升级"
)
exit /b


:u_ask_env
rem  环境不满足 —— 让用户选要不要先升级环境
set "UPENVOK=1"
echo.
echo ==================================================
echo  环境不满足要求
echo ==================================================
echo   当前 Node : !NODEVER!
echo   dsh 需要  : Node !NODEMIN! 以上
echo   打算装到 : Node !NODETARGET! ^(最新 LTS，一次升到位^)
echo.
echo   要不要先自动升级 Node 到最新 LTS，然后继续更新？
echo     [1] 升级 Node 并继续
echo     [2] 不升级，直接继续 ^(大概率会失败^)
echo     [3] 我自己处理，先退出
set "UPENV="
set /p "UPENV=     请输入: "
if "!UPENV!"=="1" (
    call :u_upgrade_node
    if "!UPFIXOK!"=="0" set "UPENVOK=0"
    exit /b
)
if "!UPENV!"=="2" exit /b
set "UPENVOK=0"
exit /b


:u_diagnose
rem  按 npm 报错里的关键词分类原因 —— 只认第一个命中的
set "UPDIAG="
set "UPFIX="
set "UPHINT="
findstr /i /c:"EBADENGINE" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=Node 版本不满足 dsh 的要求"
    set "UPFIX=node"
    set "UPHINT=可以自动升级 Node 到最新 LTS 再重试"
    goto :u_diag_done
)
findstr /i /c:"EACCES" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=全局安装目录没有写权限"
    set "UPFIX=perm"
    set "UPHINT=需要以管理员身份重开一个 cmd 窗口再试"
    goto :u_diag_done
)
findstr /i /c:"ETARGET" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=这个版本号在 npm 上不存在"
    set "UPFIX=version"
    set "UPHINT=可以改用 latest 重试"
    goto :u_diag_done
)
findstr /i /c:"ENOTFOUND" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=连不上 npm registry（DNS 解析失败）"
    set "UPFIX=net"
    set "UPHINT=多半是代理没配，可以填代理地址后重试"
    goto :u_diag_done
)
findstr /i /c:"ETIMEDOUT" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=连不上 npm registry（超时）"
    set "UPFIX=net"
    set "UPHINT=多半是代理没配，可以填代理地址后重试"
    goto :u_diag_done
)
findstr /i /c:"EINTEGRITY" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=npm 缓存校验和不匹配"
    set "UPFIX=cache"
    set "UPHINT=清掉 npm 缓存后重试"
    goto :u_diag_done
)
findstr /i /c:"ENOSPC" "%UPLOG%" >nul 2>&1
if not errorlevel 1 (
    set "UPDIAG=磁盘空间不足"
    set "UPFIX=disk"
    set "UPHINT=清出磁盘空间后再重试"
    goto :u_diag_done
)
:u_diag_done
if not defined UPDIAG (
    set "UPDIAG=原因不明"
    set "UPHINT=把下面的原始输出贴给开发者"
)
exit /b


:u_show_error
echo.
echo ==================================================
echo  更新失败
echo ==================================================
echo   原因 : !UPDIAG!
if defined UPHINT echo   建议 : !UPHINT!
echo.
echo   npm 的原始输出 ^(前 12 条错误^):
set /a UPLINE=0
for /f "delims=" %%l in ('findstr /n /i /c:"npm ERR" "%UPLOG%" 2^>nul') do (
    set /a UPLINE+=1
    if !UPLINE! LEQ 12 <nul set /p "=    %%l"
    if !UPLINE! LEQ 12 echo.
)
if !UPLINE! EQU 0 echo     ^(日志里没有 npm ERR 行，完整日志在 "%UPLOG%"^)
echo.
exit /b


:u_apply_fix
rem  按诊断出来的原因执行能自动做的修复
set "UPFIXOK=1"
if "!UPFIX!"=="node" (
    call :u_upgrade_node
    exit /b
)
if "!UPFIX!"=="perm" (
    echo.
    echo       这个脚本没法自己提权 —— 需要你以管理员身份重开一个 cmd 窗口再跑一次。
    set "UPFIXOK=0"
    exit /b
)
if "!UPFIX!"=="version" (
    echo       改用 latest 重试 ...
    set "UPCH=latest"
    exit /b
)
if "!UPFIX!"=="net" (
    call :u_ask_proxy
    exit /b
)
if "!UPFIX!"=="cache" (
    echo       清掉 npm 缓存 ...
    call npm cache clean --force >nul 2>&1
    exit /b
)
if "!UPFIX!"=="disk" (
    echo.
    echo       请先清出磁盘空间 —— npm 全局目录很容易吃掉几个 G，清完再重试。
    set "UPFIXOK=0"
    exit /b
)
set "UPFIXOK=0"
exit /b


:u_ask_proxy
echo.
echo       npm 需要通过代理访问 registry 吗？
set "UPPROXY="
set /p "UPPROXY=     代理地址（直接回车 = 不设）: "
if "!UPPROXY!"=="" exit /b
set "HTTP_PROXY=!UPPROXY!"
set "HTTPS_PROXY=!UPPROXY!"
echo       已设置代理: !UPPROXY!
exit /b




:u_find_nvm
rem  找 nvm-windows。装了 nvm 就优先用它升 Node ——
rem  winget 装的 Node 会跟 nvm 的版本目录并存，PATH 一乱就又用回旧版；
rem  而且 winget 走 nodejs.org 经常下不动，直接就失败了。
rem  探测顺序（任一命中即算装了 nvm）：
rem    1 - 当前会话的 NVM_HOME
rem    2 - 当前会话的 NVM_SYMLINK 的上级目录（nvm4w 默认 C:\nvm4w\nodejs）
rem    3 - 注册表里的 NVM_HOME（当前会话可能压根没继承到）
rem    4 - PATH 里找 nvm（装了 nvm 一般都会进 PATH）
rem    5 - 几个常见安装位置
rem  出参 : NVMHOME = nvm.exe 所在目录；同时把 NVM_HOME 设成同一个值
rem         NVMSYMLINK = node 的符号链接目录（新装的当前进程还看不到，得从注册表读）
set "NVMHOME="
set "NVMSYMLINK="
if defined NVM_HOME if exist "%NVM_HOME%\nvm.exe" set "NVMHOME=%NVM_HOME%"
if not defined NVMHOME if defined NVM_SYMLINK for %%d in ("%NVM_SYMLINK%\..") do set "NVMHOME=%%~dpd"
if not defined NVMHOME for /f "tokens=2,*" %%a in ('reg query "HKCU\Environment" /v NVM_HOME 2^>nul') do if not "%%b"=="" set "NVMHOME=%%b"
if not defined NVMHOME for /f "tokens=2,*" %%a in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v NVM_HOME 2^>nul') do if not "%%b"=="" set "NVMHOME=%%b"
if not defined NVMHOME for /f "delims=" %%p in ('where nvm 2^>nul') do if not defined NVMHOME set "NVMHOME=%%~dpp"
if not defined NVMHOME if exist "%APPDATA%\nvm\nvm.exe" set "NVMHOME=%APPDATA%\nvm"
if not defined NVMHOME if exist "%ProgramFiles%\nvm\nvm.exe" set "NVMHOME=%ProgramFiles%\nvm"
if not defined NVMHOME if exist "%SystemDrive%\nvm4w\nvm.exe" set "NVMHOME=%SystemDrive%\nvm4w"
if defined NVMHOME if exist "!NVMHOME!\nvm.exe" set "NVM_HOME=!NVMHOME!"
rem     NVM_SYMLINK —— node 命令实际所在的那个目录
if defined NVM_SYMLINK set "NVMSYMLINK=%NVM_SYMLINK%"
if not defined NVMSYMLINK for /f "tokens=2,*" %%a in ('reg query "HKCU\Environment" /v NVM_SYMLINK 2^>nul') do if not "%%b"=="" set "NVMSYMLINK=%%b"
if not defined NVMSYMLINK for /f "tokens=2,*" %%a in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v NVM_SYMLINK 2^>nul') do if not "%%b"=="" set "NVMSYMLINK=%%b"
if not defined NVMSYMLINK if exist "%ProgramFiles%\nodejs\node.exe" set "NVMSYMLINK=%ProgramFiles%\nodejs"
exit /b
:u_nvm_upgrade
rem  nvm-windows: 装一个满足 engines 要求的确切版本，然后切过去。
rem  nvm 的版本目录是 symlink，nvm use 一换，当前进程的 node 立刻就变了。
rem  连具体版本号都还不知道时（比如机器上连 npm 都没有，查不了 engines），
rem  就用 nvm 自带的 lts 别名 —— 它解析的是最新的 LTS。
set "UPFIXOK=1"
set "NVMVER="
if defined NODETARGET set "NVMVER=!NODETARGET!"
if not defined NVMVER set "NVMVER=lts"
echo       nvm 安装并切换到 Node !NVMVER! ...
"%NVM_HOME%\nvm.exe" install !NVMVER!
if errorlevel 1 (
    echo [DSH] !! nvm install 失败，可能是网络不通或该版本还没发布。
    echo       可用版本: nvm list available
    set "UPFIXOK=0"
    exit /b 1
)
"%NVM_HOME%\nvm.exe" use !NVMVER!
if errorlevel 1 (
    echo [DSH] !! nvm use 失败。
    set "UPFIXOK=0"
    exit /b 1
)
rem     nvm use 只切换符号链接，不一定能改变当前 cmd 的 PATH 顺序。
rem     把 nvm 管理的 nodejs 链接目录放到最前，避免误用 PATH 中旧的 Node。
call :u_find_nvm
if defined NVMSYMLINK (
    if not exist "!NVMSYMLINK!\node.exe" (
        echo [DSH] !! nvm 已切换，但符号链接目录里没有 node.exe: !NVMSYMLINK!
        set "UPFIXOK=0"
        exit /b 1
    )
    set "PATH=!NVMSYMLINK!;%PATH%"
)
set "NODEVER="
for /f "delims=" %%v in ('node --version 2^>nul') do set "NODEVER=%%v"
if not defined NODEVER (
    echo [DSH] !! nvm 切换后仍找不到 node。
    set "UPFIXOK=0"
    exit /b 1
)
echo       Node 现在是: !NODEVER!
if defined NODEMIN (
    call :ver_cmp "!NODEVER!" "!NODEMIN!"
    if "!VERREL!"=="newer" (
        echo [DSH] !! 当前 Node !NODEVER! 仍低于 dsh 要求的 !NODEMIN!。
        set "UPFIXOK=0"
        exit /b 1
    )
)
set "UPFIXOK=1"
exit /b 0
:u_upgrade_node
rem  nvm-windows 用户必须走 nvm —— 用 winget 再装一份 Node 会和 nvm 的
rem  版本目录并存，PATH 一乱就又用回旧版；而且 winget 拉 nodejs.org
rem  经常下不动，一升级就失败。
echo.
call :u_find_nvm
if defined NVM_HOME if exist "%NVM_HOME%\nvm.exe" (
    echo       检测到 nvm-windows ^(用 nvm 升，不用 winget^)
    call :u_nvm_upgrade
    exit /b
)
rem     没有 nvm —— 先问用户要不要装一个（比 winget 稳得多）
echo       没检测到 nvm-windows。
echo.
echo   [1] 装 nvm-windows ^(推荐^) —— 装完所有 Node 升级都走它，
echo         不会再有 winget 下不动的问题
echo   [2] 用 winget 装 Node.js LTS —— 简单，但经常下载失败
echo   [3] 我自己来，先不动 Node
set "UPNODECH="
set /p "UPNODECH=     请输入: "
call :dlog "Node 升级方式选择: !UPNODECH!"
if "!UPNODECH!"=="1" (
    call :u_install_nvm
    if "!UPFIXOK!"=="1" (
        call :u_nvm_upgrade
        exit /b
    )
    echo [DSH] nvm-windows 没装上，下面退回 winget 试一次 ...
    call :u_winget_upgrade
    exit /b
)
if "!UPNODECH!"=="2" (
    call :u_winget_upgrade
    exit /b
)
echo       好，不动 Node，已取消自动更新。
set "UPFIXOK=0"
exit /b 1
:u_install_nvm
rem  下载 nvm-windows 并启动安装向导；装完再用它装 Node。
rem  走官方 GitHub Release 的 latest 直链，不用查 API。
set "UPFIXOK=0"
set "NVMSETUP=%TMPD%\nvm-setup.exe"
set "NVMURL=https://github.com/coreybutler/nvm-windows/releases/latest/download/nvm-setup.exe"
if exist "%NVMSETUP%" del /f /q "%NVMSETUP%" >nul 2>&1
echo       正在下载 nvm-windows ^(GitHub 官方 Release^) ...
where curl.exe >nul 2>&1
if errorlevel 1 (
    echo [DSH] !! 系统里没有 curl.exe，无法自动下载 nvm-windows。
    echo       请到 https://github.com/coreybutler/nvm-windows 手工下载安装，
    echo       或者选「用 winget 装 Node.js LTS」。
    exit /b 1
)
rem     --proto "=https"：不让它被重定向到明文 http
curl.exe --fail -sS -L --proto "=https" --connect-timeout 10 --max-time 300 -o "%NVMSETUP%" "%NVMURL%" 2>nul
if errorlevel 1 (
    echo [DSH] !! nvm-windows 安装包下载失败 ^(多半是 GitHub 连不上^)。
    if exist "%NVMSETUP%" del /f /q "%NVMSETUP%" >nul 2>&1
    exit /b 1
)
if not exist "%NVMSETUP%" (
    echo [DSH] !! nvm-windows 安装包下载失败 ^(安装包文件不存在^)。
    exit /b 1
)
rem     ★ 下载完先验大小 + 验签，再决定要不要执行 ——
rem       紧接着就是 start 执行，验不过等于把任意远程代码送到 UAC 窗口。
set "NVMSZ="
for %%s in ("%NVMSETUP%") do set "NVMSZ=%%~zs"
if not defined NVMSZ set "NVMSZ=0"
if !NVMSZ! LSS 50000 (
    echo [DSH] !! 安装包大小不对 ^(只有 !NVMSZ! 字节^)，多半下到了错误页面，已中止。
    del /f /q "%NVMSETUP%" >nul 2>&1
    exit /b 1
)
set "NVMSIG=0"
for /f "usebackq delims=" %%s in (`powershell -NoProfile -Command "$s=Get-AuthenticodeSignature -LiteralPath $env:NVMSETUP -EA SilentlyContinue; if($s){ $s.Status.ToString() }" 2^>nul`) do set "NVMSIG=%%s"
call :dlog "nvm-setup.exe 大小=!NVMSZ! 签名状态=!NVMSIG!"
if "!NVMSIG!"=="HashMismatch" (
    echo [DSH] !! 安装包签名校验失败 ^(文件在传输后被改过^)，拒绝执行。
    del /f /q "%NVMSETUP%" >nul 2>&1
    exit /b 1
)
if "!NVMSIG!"=="NotSigned" (
    echo.
    echo [DSH] !! nvm-setup.exe 没有数字签名 ^(官方包本来就没签^)。
    echo        它会弹 UAC 以管理员身份运行 —— 确认这个包来自官方 GitHub 再继续。
    echo        要自己核对: https://github.com/coreybutler/nvm-windows/releases
    set "NVMANS="
    set /p "NVMANS=     确认继续?（输入 Y 继续，其它键取消）: "
    if /i not "!NVMANS!"=="y" (
        echo [DSH] 已取消，没装任何东西。
        del /f /q "%NVMSETUP%" >nul 2>&1
        exit /b 1
    )
)
echo       下载完成: %NVMSETUP%
echo       正在启动安装向导 ...
echo         - 会弹出「用户账户控制」窗口，点「是」
echo         - 一路 Next，装完点 Finish
start "" "%NVMSETUP%"
rem     等它装完 —— nvm.exe 一出现就算好了，最多等 3 分钟
set /a UWAIT=0
:u_nvm_wait
timeout /t 3 /nobreak >nul 2>&1 || ping -n 4 127.0.0.1 >nul 2>&1
call :u_find_nvm
if defined NVM_HOME if exist "%NVM_HOME%\nvm.exe" goto :u_nvm_ready
set /a UWAIT+=3
if !UWAIT! GTR 180 (
    echo [DSH] !! 等了 3 分钟还没发现 nvm-windows。
    echo       装好了可以重跑一次；也可以自己去 https://github.com/coreybutler/nvm-windows 装。
    exit /b
)
goto :u_nvm_wait
:u_nvm_ready
echo       nvm-windows 装好了: %NVM_HOME%
rem     新装的环境变量当前进程还看不到，把 node 的符号链接目录加进 PATH
if defined NVMSYMLINK set "PATH=!NVMSYMLINK!;%PATH%"
set "UPFIXOK=1"
exit /b


:u_winget_upgrade
set "UPFIXOK=0"
rem  winget 兜底 —— 拉 nodejs.org，经常下不动
echo       正在通过 winget 升级 Node.js LTS ...
where winget >nul 2>&1
if errorlevel 1 (
    echo [DSH] !! 系统里没有 winget，没法自动升级 Node。
    echo       请到 https://nodejs.org/ 下载安装 LTS 后重试。
    set "UPFIXOK=0"
    exit /b 1
)
winget list --id OpenJS.NodeJS.LTS >nul 2>&1
if errorlevel 1 (
    winget install --id OpenJS.NodeJS.LTS --source winget --accept-package-agreements --accept-source-agreements --silent
) else (
    winget upgrade --id OpenJS.NodeJS.LTS --source winget --accept-package-agreements --accept-source-agreements --silent
)
if errorlevel 1 (
    echo [DSH] !! winget 安装/升级失败，请检查 winget 源或网络后重试。
    set "UPFIXOK=0"
    exit /b 1
)
rem     升级完了不代表命令会用新的 —— 新旧 node 可能并存，PATH 里老的排前面。
rem     所以这里扫一遍机器上所有 node.exe，挑版本最高的那个，把它的目录
rem     插到当前进程 PATH 最前面，后面的 npm 调用就都用新版本了。
set "OLDDIR="
for %%d in ("!UNODE!") do set "OLDDIR=%%~dpd"
call :u_refresh_path
call :u_pick_node
set "NODEVER="
for /f "delims=" %%v in ('node --version 2^>nul') do set "NODEVER=%%v"
if not defined NODEVER (
    echo [DSH] !! 升级后仍找不到 node，请重开一个 cmd 窗口再试。
    set "UPFIXOK=0"
    exit /b 1
)
if defined UNODE (
    set "UNDV=%TMPD%\nodenew.txt"
    "!UNODE!" --version > "%TMPD%\nodenew.txt" 2>nul
    set "NODENEW="
    for /f "usebackq delims=" %%v in (`type "%TMPD%\nodenew.txt"`) do set "NODENEW=%%v"
    for %%d in ("!UNODE!") do echo       改用 node: %%~fd  ^(!NODENEW!^)
)
echo       Node 现在是: !NODEVER!
if defined NODEMIN (
    call :ver_cmp "!NODEVER!" "!NODEMIN!"
    if "!VERREL!"=="newer" (
        echo [DSH] !! 当前 Node !NODEVER! 仍低于 dsh 要求的 !NODEMIN!，升级未达标。
        set "UPFIXOK=0"
        exit /b 1
    )
)
echo       新开的 cmd 窗口要一直用新版，去「系统属性 - 环境变量」里
echo       把 PATH 里旧的 node 目录删掉或挪到最后。
set "UPFIXOK=1"
exit /b 0


:u_pick_node
set "UNODE="
set "UVNEW="
set "UVNEWMAJ="
set "UVNEWMIN="
set "UVNEWPAT="
rem  PATH 里的那些
for /f "delims=" %%p in ('where node 2^>nul') do call :u_node_cand "%%p"
rem  常见安装位置（winget / MSI / 用户级），可能不在 PATH 里
call :u_node_cand "%ProgramFiles%\nodejs\node.exe"
call :u_node_cand "%ProgramFiles(x86)%\nodejs\node.exe"
call :u_node_cand "%LOCALAPPDATA%\Programs\nodejs\node.exe"
if not defined UNODE exit /b
rem  把它的目录插到 PATH 最前面 —— 后面的 npm 调用就都走新版本
for %%d in ("!UNODE!") do set "UNDIR=%%~dpd"
set "PATH=!UNDIR!;%PATH%"
exit /b


:u_node_cand
rem  拿候选 node.exe 的完整版本号，按主 / 次 / 修订版本比较。
call :path_exists "%~1"
if errorlevel 1 exit /b
set "UVC="
for /f "delims=" %%v in ('"%~1" --version 2^>nul') do set "UVC=%%v"
if not defined UVC exit /b
set "UVMJ="
set "UVMN="
set "UVPT="
for /f "tokens=1-3 delims=.v-" %%a in ("!UVC!") do (
    set "UVMJ=%%a"
    set "UVMN=%%b"
    set "UVPT=%%c"
)
if not defined UVMJ exit /b
if not defined UVMN set "UVMN=0"
if not defined UVPT set "UVPT=0"
if defined UVNEW (
    if !UVNEWMAJ! GTR !UVMJ! exit /b
    if !UVNEWMAJ! EQU !UVMJ! if !UVNEWMIN! GTR !UVMN! exit /b
    if !UVNEWMAJ! EQU !UVMJ! if !UVNEWMIN! EQU !UVMN! if !UVNEWPAT! GEQ !UVPT! exit /b
)
set "UVNEW=!UVC!"
set "UVNEWMAJ=!UVMJ!"
set "UVNEWMIN=!UVMN!"
set "UVNEWPAT=!UVPT!"
set "UNODE=%~1"
exit /b
:u_refresh_path
rem  升级完 Node 后，当前进程的 PATH 还是旧的 —— 从注册表把新的读出来拼上
set "UUSERPATH="
set "USYSPATH="
for /f "tokens=2,*" %%a in ('reg query "HKCU\Environment" /v Path 2^>nul') do set "UUSERPATH=%%b"
for /f "tokens=2,*" %%a in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v Path 2^>nul') do set "USYSPATH=%%b"
rem     顺序必须跟 Windows 的实际优先级一致：用户 PATH 在系统 PATH 前面。
rem     反过来拼的话，机器级的旧 node 会盖住用户目录里的新 node。
if defined USYSPATH set "PATH=%PATH%;%USYSPATH%"
if defined UUSERPATH set "PATH=%UUSERPATH%;%PATH%"
exit /b



:u_install_ok
echo [5/6] 安装完成
goto :u_after_install


:u_try_fix
if "!UPFIX!"=="" goto :u_install_fail
set "UPANS="
set /p "UPANS=     要不要按上面的建议自动处理并重试?（y/N）: "
if /i not "!UPANS!"=="y" goto :u_install_fail
call :u_apply_fix
if "!UPFIXOK!"=="0" goto :u_install_fail
set /a UPTRIES+=1
if !UPTRIES! GTR 2 goto :u_install_fail
echo.
echo       正在重试 ^(第 !UPTRIES! 次^) ...
call :u_install
if "!UPDONE!"=="1" goto :u_install_ok
call :u_diagnose
call :u_show_error
goto :u_try_fix


:u_install_fail
echo.
echo [DSH] !! 更新失败。备份还在： !UPBK!
echo       想看原始日志： "%UPLOG%"
set "RC=1"
goto :up_restart


:u_after_install
rem     这里只应该从 :u_install_ok 进来 —— 装失败的话必须走 :u_install_fail，
rem     否则会打印「更新完成」并且返回 0。
if not "!UPDONE!"=="1" goto :u_install_fail
rem ---------- 清理（洁癖）----------
echo       清理 npm 缓存 ...
if "!PMGR!"=="pnpm" (
    call pnpm store prune
) else (
    call npm cache clean --force
)

rem ---------- 6/6 版本对比 ----------
rem     装完先重新定位一次 dsh —— 本进程启动时它可能还没装、或不在 PATH 上
call :dlog "--- 6/6 版本对比 ---"
call :resolve_dsh
call :up_version
set "NEWVER="
if not "!CURVER!"=="" set "NEWVER=!CURVER!"
echo.
echo [6/6] 更新完成
if "!OLDVER!"=="" (
    echo       旧版本 : 读不到 ^(之前就没定位到 dsh，跳过版本对比^)
) else (
    echo       旧版本 : !OLDVER!
)
if "!NEWVER!"=="" (
    echo       新版本 : 读不到 ^(装完没在预期位置找到 package.json^)
) else (
    echo       新版本 : !NEWVER!
)
if not "!OLDVER!"=="" if not "!NEWVER!"=="" if not "!OLDVER!"=="!NEWVER!" echo       -^> 版本已变化
echo.
if not "!OLDVER!"=="" echo       要回滚: npm install -g @deepseek-ai/dsh@!OLDVER!
if "!OLDVER!"=="" echo       ^(旧版本号读不到，给不出回滚命令；备份仍在 !UPBK!^)
echo       备份位置: !UPBK!
echo.
echo       提醒:
echo         - dsh 是开发者预览版，跨版本有破坏性变更，会话日志格式可能已改写
echo         - 插件是另一条更新通道(走 dsh plugin / pnpm)，本次没动
echo         - 更新完建议在 Web UI 里确认插件和模型配置是否正常

rem ---------- 重新启动 ----------



rem ===================================================================
rem  子过程：更新失败诊断 + 自修复
rem    设计：先把 npm 的输出抓下来，按关键词分类原因，
rem          再把「能自动修的」摆出来让用户选要不要修、修完自动重试。
rem ===================================================================



:up_restart
if "!WASRUNNING!"=="1" (
    echo [DSH] 重新启动服务 ...
    goto :launch
)
echo [DSH] 需要时用菜单 [01] 启动。
goto :after
rem ===================================================================
rem  子过程：读当前 dsh 版本号（纯数字版本，供回滚用）
rem ===================================================================




:up_version
rem  不执行 dsh 拿版本号，直接读它自己的 package.json。
rem  原因有三个：
rem    1. dsh.cmd 是 .bat，在 .bat 里不加 call 调用会丢弃父脚本
rem    2. 万一 --version 在某个版本上行为变了，会直接把脚本卡死
rem    3. dsh 装在非常规位置时，执行它反而更慢
rem  读 package.json：秒回、不联网、不可能卡。
rem  探测顺序（谁先存在读谁，全自动）：
rem    1. dsh.cmd 同级的 node_modules       —— npm 全局安装的标准布局
rem    2. npm root -g
rem    3. pnpm root -g
rem    4. dsh.cmd 上一级 / 上两级的 node_modules —— shim 与包不同级时的布局
rem  一个都找不到时 VEROK=0，界面会明说「版本号读不到」，
rem  而不是留个空值让人以为「版本没变」。
set "CURVER="
set "VERPATH="
set "VEROK=1"
if "!DSH_MISSING!"=="1" exit /b
set "PKGJSON="
call :ver_probe "!DSH_DIR!node_modules"
if not defined PKGJSON call :ver_probe_npm
if not defined PKGJSON call :ver_probe_pnpm
if not defined PKGJSON call :ver_probe "!DSH_DIR!..\node_modules"
if not defined PKGJSON call :ver_probe "!DSH_DIR!..\..\node_modules"
if not defined PKGJSON (
    set "VEROK=0"
    exit /b
)
set "VERPATH=%PKGJSON%"
set "VUTMP=%TMPD%\upver.txt"
powershell -NoProfile -Command "(Get-Content -LiteralPath $env:PKGJSON -Raw -EA SilentlyContinue | ConvertFrom-Json).version" > "%VUTMP%" 2>&1
for /f "usebackq delims=" %%v in (`type "%VUTMP%"`) do set "CURVER=%%v"
if not defined CURVER set "VEROK=0"
exit /b


rem ===================================================================
rem  子过程：在一个 node_modules 根下找 @deepseek-ai/dsh/package.json
rem ===================================================================


:ver_probe
if not exist "%~1\@deepseek-ai\dsh\package.json" exit /b
set "PKGJSON=%~1\@deepseek-ai\dsh\package.json"
exit /b


rem ===================================================================
rem  子过程：从 npm / pnpm 的全局根目录找
rem ===================================================================


:ver_probe_npm
set "PROBE_DIR="
for /f "delims=" %%d in ('npm root -g 2^>nul') do set "PROBE_DIR=%%d"
if not defined PROBE_DIR exit /b
call :ver_probe "!PROBE_DIR!"
exit /b


:ver_probe_pnpm
set "PROBE_DIR="
for /f "usebackq delims=" %%d in (`pnpm root -g 2^>nul`) do set "PROBE_DIR=%%d"
if not defined PROBE_DIR exit /b
call :ver_probe "!PROBE_DIR!"
exit /b
rem ===================================================================
rem  子过程：备份 ~/.dsh
rem    - 关键配置(小，必备份)
rem    - 整个目录(含会话日志，官方要求更新前先备份)
rem ===================================================================




:up_backup
set "UPBK="
set "UPBKOK=0"
set "BKFAIL=0"
set "BKPART=0"
set "BKMSG="
set "UPTS="
for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "UPTS=%%t"
if not defined UPTS set "UPTS=manual"
rem  和菜单里的备份放同一个地方（%USERPROFILE%\.dsh-backup\ 下），
rem     两套备份实现从此只有一个位置，备份管理器也只需要认这一处。
set "BKRN=%RANDOM%"
if not exist "%USERPROFILE%\.dsh-backup\" mkdir "%USERPROFILE%\.dsh-backup" >nul 2>&1
set "UPBK=%USERPROFILE%\.dsh-backup\!UPTS!-!BKRN!"
mkdir "!UPBK!" >nul 2>&1
if not exist "!UPBK!\" exit /b 1
rem     备份里有明文凭据 —— 跟菜单备份一样收紧 ACL
icacls "!UPBK!" /inheritance:r /grant:r "%USERDOMAIN%\%USERNAME%:F" /grant:r "SYSTEM:F" >nul 2>&1
for %%f in (settings.yaml .credentials.yaml .env) do (
    if exist "%DSH_HOME%\%%f" (
        copy /y "%DSH_HOME%\%%f" "!UPBK!\" >nul 2>&1
        if errorlevel 1 set "BKFAIL=1"
    )
)
rem 备份的是 %DSH_HOME% 本体 —— DSH_HOME 改了也能备对，不会备错目录
rem     logs 不备份 —— 里面是正在被 dsh 写的活文件，robocopy 拷不动。
rem     robocopy 的退出码是位标志：0-7 正常，8 = 有文件被占用跳过，
rem     16 以上才是致命错误。dsh 正在跑的时候被占用是常态，
rem     不能因为这个就把整个更新判成失败。
echo       正在备份整个 DSH_HOME ^(开始 !TIME!^) ...
robocopy "%DSH_HOME%" "!UPBK!\dsh" /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NP /TEE /XD cache logs /LOG+:"!UPBK!\robocopy.log"
call :bk_robocopy_rc %errorlevel%
rem  ★ 致命错误（16+）必须让更新中止 —— 带着空备份升级不是「有备份的升级」。
rem    8（文件被占用）不算失败，dsh 跑着的时候那是常态。
if %BKRC% GEQ 16 (
    set "UPBKOK=0"
    set "RC=1"
    echo [DSH] !! 备份失败，robocopy 退出码 %BKRC%
    exit /b 1
)
if "!BKFAIL!"=="1" exit /b 1
if "!BKPART!"=="1" echo       注意: !BKMSG!，明细见 "!UPBK!\robocopy.log"
set "UPBKOK=1"
echo       备份完成: !UPBK!
exit /b 0
rem ============================================================
rem  安装插件
rem  用法: dsh-panel.bat pluginadd <包名>
rem
rem  dsh 的插件通道完全转发给 profile 目录里的 pnpm，
rem  所以 pnpm 没装的话这一步一定失败 —— 先检查再动手。
rem ===================================================================




:pluginadd
echo.
set "ADDPKG=%~2"
if not defined ADDPKG set /p "ADDPKG=     要安装的插件包名（npm 名 / github:owner/repo）: "
if not defined ADDPKG (
    echo [DSH] 没指定包名，没动任何东西。
    echo       先选菜单 [09] 看已装了哪些。
    goto :after
)
rem     包名要拼进命令行传给 dsh，call 还会二次解析命令行 ——
rem     先按 npm 命名规则卡一道，挡掉引号和 & 之类。
rem     写到临时文件里再校验（前面加个 x 前缀）：
rem     直接 echo 的坑 —— 包名正好叫 "off" 时会把命令回显整个关掉；
rem     直接 echo( 的坑 —— 括号会被 cmd 当成块的开头。
2>nul >"%TMPD%\pkgname.txt" echo x!ADDPKG!
findstr /r /c:"^x[a-zA-Z0-9@][a-zA-Z0-9@:._/-]*$" "%TMPD%\pkgname.txt" >nul 2>&1
if errorlevel 1 (
    echo [DSH] 包名格式不合法，已拒绝。
    echo        只允许字母、数字和 @ : . _ / -（如 @scope/name 或 github:owner/repo）
    set "RC=1"
    goto :after
)
if "!DSH_MISSING!"=="1" (
    echo [DSH] !! 还没装 dsh，先选菜单 [01] 安装运行环境。
    set "RC=1"
    goto :after
)
call :need_pnpm
if errorlevel 1 (
    set "RC=1"
    goto :after
)
echo.
echo  即将安装: !ADDPKG!
echo  profile : %PROFILE%
echo.
set "ANS="
set /p "ANS=     确认?（y/N）: "
if /i not "!ANS!"=="y" (
    echo [DSH] 已取消。
    goto :after
)
rem 装之前先备份 profile 配置
call :rm_backup
if not "!RMBKOK!"=="1" if not "!RMEMPTY!"=="1" (
    echo [DSH] !! profile 配置备份失败，取消安装。
    set "RC=1"
    goto :after
)
echo [DSH] 安装中 ^(可能要几分钟，请耐心等待^) ...
rem     同样走子进程 + 硬超时 —— dsh 是长驻进程，参数不被支持时会一直挂着。
    rem     包名已过白名单（不含空格与引号），所以这里不需要再套引号 ——
    rem     少一层引号就少一处配对风险。
set "DSHCMD=plugin --profile %PROFILE% add !ADDPKG!"
call :run_dsh 300000
if errorlevel 1 (
    echo.
    echo [DSH] !! 安装失败。常见原因：
    echo        - 包名写错了（npm 包名和 GitHub 仓库名常常不一样）
    echo        - Git 源插件要跑构建脚本，pnpm 默认会拦:
    echo          按 dsh 打印出来的键名，加到该 profile 的 pnpm-workspace.yaml
    echo          的 allowBuilds 里，再重跑一次
    echo        - 网络/镜像源不通: npm config set registry https://registry.npmjs.org
    echo        - 完整日志: %DSH_HOME%\profiles\%PROFILE%\.plugin-manager\logs\
    set "RC=1"
    goto :after
)
echo.
echo [DSH] 安装完成: !ADDPKG!
echo [DSH] 需要重启 dsh web 才生效（运行中的进程还留着旧的插件集合）。
echo.
set "ANS="
set /p "ANS=     现在就重启 dsh?（y/N）: "
if /i "!ANS!"=="y" goto :restart
echo [DSH] 需要时用菜单 [04] 重启。
goto :after
rem ===================================================================
rem  子过程：检查 pnpm 在不在 PATH 上
rem    dsh 的插件通道完全依赖它，不在就一定失败
rem    退出码 0 = 有，1 = 没有
rem ===================================================================




:need_pnpm
set "PNPMVER="
for /f "delims=" %%v in ('pnpm --version 2^>nul') do set "PNPMVER=%%v"
if defined PNPMVER exit /b 0
echo [DSH] !! 找不到 pnpm —— dsh 的插件通道完全依赖它，
echo       装插件 / 卸插件都会失败在这一步。
echo       装一下:  npm install -g pnpm
echo       装完要新开一个 cmd 窗口，PATH 才会生效。
echo       （也可以选菜单 [01] 一键补齐运行环境）
exit /b 1


rem ===================================================================
rem ===================================================================
rem  删除插件
rem  用法: dsh-panel.bat remove <包名>
rem  dsh plugin remove 会清掉依赖和 bundle 层两处，
rem  但 cordis.patch.yml 是你自己的覆盖层，它不管 —— 必须手动清。
rem ===================================================================




:remove
echo.
set "RMPKG=%~2"
if not defined RMPKG set /p "RMPKG=     要卸载的插件包名（完整名，如 dsh-vitals 或 @scope/name）: "
if not defined RMPKG (
    echo [DSH] 没指定包名，没动任何东西。
    echo       先选菜单 [09] 查看插件列表。
    goto :after
)
rem     同上：包名会进命令行，call 二次解析之前先卡一道格式。
2>nul >"%TMPD%\pkgname.txt" echo x!RMPKG!
findstr /r /c:"^x[a-zA-Z0-9@][a-zA-Z0-9@:._/-]*$" "%TMPD%\pkgname.txt" >nul 2>&1
if errorlevel 1 (
    echo [DSH] 包名格式不合法，已拒绝。
    echo        只允许字母、数字和 @ : . _ / -（如 dsh-vitals 或 @scope/name）
    set "RC=1"
    goto :after
)
echo.
echo  即将卸载: !RMPKG!
echo  profile : %PROFILE%
echo.
echo    提示: 想清理历史备份请选菜单 [16]
set "ANS="
set /p "ANS=     确认?（y/N）: "
if /i not "!ANS!"=="y" (
    echo [DSH] 已取消。
    goto :after
)

if "!DSH_MISSING!"=="1" (
    echo [DSH] !! 找不到 dsh 命令，请先修复 dsh 安装环境。
    set "RC=1"
    goto :after
)
call :need_pnpm
if errorlevel 1 (
    set "RC=1"
    goto :after
)

rem --- 1. 备份 profile 配置（官方建议：package.json / lockfile / workspace / patch 一起备）---
call :rm_backup
if not "!RMBKOK!"=="1" if not "!RMEMPTY!"=="1" (
    echo [DSH] !! profile 配置备份失败，取消卸载。
    set "RC=1"
    goto :after
)

rem --- 2. 官方建议卸载前先停掉 dsh，避免删到一半 ---
call :port_pid
set "WASRUNNING=0"
if defined PORT_PID (
    echo [DSH] 先停掉运行中的实例 ^(PID !PORT_PID!^) ...
    call :do_stop
    if not "!KILLFAIL!"=="" (
        echo [DSH] !! 无法安全停止 PID !KILLFAIL!，取消插件卸载。
        set "RC=1"
        goto :after
    )
    call :wait_port_free
    call :port_pid
    if defined PORT_PID (
        echo [DSH] !! 端口 %PORT% 仍被占用 ^(PID !PORT_PID!^)，取消插件卸载。
        set "RC=1"
        goto :after
    )
    set "WASRUNNING=1"
)

rem --- 3. 卸载（转发给 profile 目录里的 pnpm remove）---
echo [DSH] 卸载中 ^(可能要几分钟，请耐心等待^) ...
rem     同样走子进程 + 硬超时 —— dsh 是长驻进程，参数不被支持时会一直挂着。
    rem     同上：包名无空格，不套引号。
set "DSHCMD=plugin --profile %PROFILE% remove !RMPKG!"
call :run_dsh 300000
if errorlevel 1 (
    echo.
    echo [DSH] !! 卸载失败。常见原因：
    echo        - 包名写错了（先用菜单 [09] 抄准确的名字）
    echo        - 这个插件被别的插件依赖（dsh plugin --profile %PROFILE% why !RMPKG!）
    echo        - 插件包本身损坏（git 源没提交构建产物，换 npm 源重装）
    echo       配置备份在: !RMBK!
    set "RC=1"
    goto :after
)
echo.
echo [DSH] 已卸载 !RMPKG!

rem --- 4. cordis.patch.yml 不归 dsh 管，提醒手动清 ---
if exist "%PROFDIR%\cordis.patch.yml" (
    findstr /i /c:"!RMPKG!" "%PROFDIR%\cordis.patch.yml" >nul 2>&1
    if not errorlevel 1 (
        echo.
        echo [DSH] !! 注意：cordis.patch.yml 里还留着 !RMPKG! 的配置。
        echo        这层是你自己的覆盖层，dsh plugin remove 不会碰它。
        echo        请手动打开删掉那一段:
        echo            %PROFDIR%\cordis.patch.yml
    )
)
echo.
echo [DSH] 配置备份: !RMBK!
echo [DSH] 需要重启 dsh web 才生效（运行中的进程还留着旧的插件集合）。
if "!WASRUNNING!"=="1" (
    echo.
    set /p "ANS=     现在就重新启动 dsh?（y/N）: "
    if /i "!ANS!"=="y" (
        goto :launch
    )
)
echo.
echo [DSH] 需要时用菜单 [01] 启动。
goto :after
rem ===================================================================
rem  子过程：备份 profile 配置（卸载插件前）
rem    package.json / pnpm-lock.yaml / pnpm-workspace.yaml / cordis.patch.yml
rem    要一起备：锁文件记录了解析出的依赖图，workspace 里可能有构建放行策略
rem ===================================================================




:rm_backup
set "RMBK="
set "RMBKOK=0"
set "RMTS="
for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "RMTS=%%t"
if not defined RMTS set "RMTS=manual"
set "RMBK=%USERPROFILE%\.dsh-backup-plugins-!RMTS!-%RANDOM%"
mkdir "!RMBK!" >nul 2>&1
if not exist "!RMBK!\" (
    echo [DSH] !! 备份目录建不出来，为安全起见中止。
    set "RC=1"
    exit /b 1
)
icacls "!RMBK!" /inheritance:r /grant:r "%USERDOMAIN%\%USERNAME%:F" /grant:r "SYSTEM:F" >nul 2>&1
set "RMBKOK=1"
set "RMFOUND=0"
set "RMEMPTY=0"
for %%f in (package.json pnpm-lock.yaml pnpm-workspace.yaml cordis.patch.yml) do (
    if exist "%PROFDIR%\%%f" (
        set "RMFOUND=1"
        copy /y "%PROFDIR%\%%f" "!RMBK!\" >nul 2>&1
        if errorlevel 1 set "RMBKOK=0"
    )
)
for %%f in (package.json pnpm-lock.yaml pnpm-workspace.yaml cordis.patch.yml) do (
    if exist "%PROFDIR%\%%f" if not exist "!RMBK!\%%f" set "RMBKOK=0"
)
rem     「profile 还是空的，没东西可备」跟「备份动作失败」是两回事 ——
rem     前者不该把整个操作取消掉，用 RMEMPTY 标出来。
if "!RMFOUND!"=="0" (
    set "RMEMPTY=1"
    set "RMBKOK=0"
    echo [DSH] profile 目录里还没有配置文件，没有需要备份的内容。
) else if "!RMBKOK!"=="1" (
    echo [DSH] profile 配置已备份: !RMBK!
) else (
    echo [DSH] !! profile 配置备份不完整: !RMBK!
    set "RC=1"
)
exit /b
rem ===================================================================
rem  诊断模式：把命令回显打开，一步步看它停在哪条
rem  用法: dsh-panel.bat debug
rem ===================================================================

rem ===================================================================
rem  卸载 / 清理 —— 卸载本体、清数据、管备份
rem  用法: dsh-panel.bat uninstall
rem
rem  每一项三个状态，输入编号循环切换：
rem    保留       不动它
rem    备份后删   先备份再删
rem    直接删     不备份直接删
rem
rem  删本体时强制连带取消登录自启 —— 本体没了自启留着只会天天报错。
rem  备份统一落在 $DSH_HOME/backup/，卸载时整体搬到
rem  %USERPROFILE%/.dsh-archive/，这样卸载完备份还在。
rem
rem  绝对不碰：~/.agents 跟别的 agent 工具共享、Node.js / npm / pnpm。
rem ===================================================================


:uninstall
echo.
echo  ==================== 卸载 dsh / 清理数据 ====================
echo   每项三个状态，输入编号循环切换:
echo     保留     不动它
echo     备份后删 先备份再删
echo     直接删   不备份直接删
echo   真正删除前会再确认一次。
echo   DSH_HOME : %DSH_HOME%
echo.
echo   [1] 卸载 dsh 本体 / 清理数据
echo   [2] 只管理历史备份        查看 / 逐个删除，不用卸载任何东西
echo   [0] 返回
set "UIN="
set /p "UIN=     请输入: "
if "!UIN!"=="1" goto :u_step1
if "!UIN!"=="2" goto :u_bkon
goto :after


rem ------------------------------------------------------------------
rem  独立入口：只管备份，不卸载任何东西
rem ------------------------------------------------------------------


:u_bkon
echo.
call :u_bk_manage "历史备份管理"
call :u_bkselcount
if !BKSEL! EQU 0 (
    echo.
    echo [DSH] 没有勾选任何备份，未删除任何东西。
    call :dlog "备份管理：一项都没勾选"
    goto :after
)
echo.
echo [DSH] 即将删除上面勾选的 !BKSEL! 个备份，删了就没了。
set "ANS="
set /p "ANS=     确认删除?（输入 Y 才会删；回车或其它键都取消）: "
call :dlog "备份删除确认：用户输入「!ANS!」"
if /i not "!ANS!"=="y" (
    echo [DSH] 已取消，一个都没删。
    call :dlog "备份删除：用户取消，未删任何东西"
    goto :after
)
call :u_delete_backups
echo.
echo [DSH] 备份清理完成。
goto :after


rem ------------------------------------------------------------------
rem  第 1 步：逐项设定状态
rem ------------------------------------------------------------------


:u_step1
set "T1=2"
set "T2=0"
set "T3=0"
set "T4=0"
set "T5=0"
set "T6=0"
set "T7=0"
set "T8=0"
set "T9=2"
set "T10=2"

:u_step1_loop
if not defined DBG cls
echo.
echo  ==================== 第 1 步 / 共 3 步 ====================
echo   输入编号切换状态，a 全标成备份后删，n 全标成保留
echo   直接回车进入下一步
echo.
call :u_mark !T1! " 1. dsh 本体        " "卸载全局包 @deepseek-ai/dsh + dsh 命令"
call :u_mark !T2! " 2. 配置层          " ".env / cordis.patch.yml / AGENTS.md / skills"
call :u_mark !T3! " 3. 登录凭据        " ".credentials.yaml / settings.yaml"
call :u_mark !T4! " 4. 会话历史        " "sessions"
call :u_mark !T5! " 5. profile         " "profiles  含已装插件"
call :u_mark !T6! " 6. 其它数据        " "storages / attachments / dsh-runtimes / liveshare"
call :u_mark !T7! " 7. 状态与日志      " "logs / .anonymous-user-id / llm-deepseek / office-kit"
call :u_mark !T8! " 8. 缓存            " "cache / speech-to-text"
call :u_mark !T9! " 9. 登录自启        " "启动文件夹里的 DSH-Panel.vbs"
call :u_mark !T10! "10. 脚本临时文件    " "%TMPD%\hidden.vbs"
echo.
set "UIN="
set /p "UIN=     请输入: "
if "!UIN!"=="" goto :u_step2
if /i "!UIN!"=="a" call :u_all 1
if /i "!UIN!"=="n" call :u_all 0
if "!UIN!"=="1" call :u_toggle T1 2
if "!UIN!"=="2" call :u_toggle T2 3
if "!UIN!"=="3" call :u_toggle T3 3
if "!UIN!"=="4" call :u_toggle T4 3
if "!UIN!"=="5" call :u_toggle T5 3
if "!UIN!"=="6" call :u_toggle T6 3
if "!UIN!"=="7" call :u_toggle T7 3
if "!UIN!"=="8" call :u_toggle T8 3
if "!UIN!"=="9" call :u_toggle T9 3
if "!UIN!"=="10" call :u_toggle T10 3
goto :u_step1_loop


rem ------------------------------------------------------------------
rem  第 2 步：历史备份管理
rem ------------------------------------------------------------------


:u_step2
call :u_bk_manage "第 2 步 / 共 3 步 · 历史备份"
goto :u_step3


rem ------------------------------------------------------------------
rem  备份管理：列出所有历史备份，逐个勾选要删的
rem    入参 : %1 = 界面标题
rem    出参 : BKFn —— 第 n 项的勾选标志（1 = 勾上了），空 = 一个都没勾
rem    退出 : 回车结束勾选并返回调用方
rem ------------------------------------------------------------------


:u_bk_scan
rem  列出所有历史备份目录，一行一个完整路径。
rem  刻意不切分：以前用 delims=# + tokens=1,2 去切「路径#时间」，
rem  输出格式一有出入 token 就变空，后面删的全是个空路径。
set "BKCNT=0"
for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$l=@(); $l+=@(Get-ChildItem -LiteralPath (Join-Path $env:USERPROFILE '.dsh-backup') -Directory -EA SilentlyContinue); $l+=@(Get-ChildItem -Path $env:USERPROFILE -Directory -Filter '.dsh-backup-*' -EA SilentlyContinue); $l+=@(Get-ChildItem -LiteralPath (Join-Path $env:DSH_HOME 'backup') -Directory -EA SilentlyContinue); $l+=@(Get-ChildItem -LiteralPath (Join-Path $env:USERPROFILE '.dsh-archive') -Directory -EA SilentlyContinue); foreach($d in $l){ $d.FullName }" 2^>nul`) do (
    set /a BKCNT+=1
    set "BKN!BKCNT!=%%a"
)
exit /b


:u_bk_verify
rem  扫完自检：每一项都得是「存在着的路径」。
rem  以前这一步没有 —— 路径拿不到就照样往下走，最后删了个寂寞。
set /a BKBAD=0
set "BKSAMPLE="
for /l %%i in (1,1,!BKCNT!) do (
    if not defined BKN%%i (
        set /a BKBAD+=1
    ) else (
        if not exist "!BKN%%i!\" set /a BKBAD+=1
    )
    if defined BKN%%i if not defined BKSAMPLE set "BKSAMPLE=!BKN%%i!"
)
call :dlog "备份扫描：共 !BKCNT! 个，其中 !BKBAD! 个路径无效；样本: !BKSAMPLE!"
if !BKBAD! GTR 0 (
    echo       !! 备份列表解析有问题 ^(有 !BKBAD! 项没拿到有效路径^)，先别删。
    echo          详细情况见调试日志: "%LOGFILE%"
)
exit /b
:u_bk_manage
set "BKTITLE=%~1"
if not defined BKTITLE set "BKTITLE=历史备份管理"
set "BKCNT=0"
rem     每一项一个标志位 BKFn = 1 表示勾上了。
rem     显示的、算出来的、真删的 —— 全部读这同一份数据，
rem     不会再出现「界面说选了 N 项，删的时候却说没选」这种自相矛盾。
for /l %%n in (1,1,50) do set "BKF%%n="
rem  只扫一次并缓存 —— 每次重画都重扫的话顺序会变，勾选就错位了
call :u_bk_scan
call :u_bk_verify

:u_bk_manage_loop
if not defined DBG cls
echo.
echo  ==================== !BKTITLE! ====================
call :u_bkselcount
echo   勾选 = 删掉它，不勾 = 保留
echo   输入编号切换 ^(1 2 3 ...^)，a 全选，n 全不选
echo   选完直接回车，接下来会问你要不要真删
echo   当前: 已选 !BKSEL! / 共 !BKCNT! 项
echo.
if !BKCNT! EQU 0 echo     没有找到历史备份。
if !BKCNT! GTR 0 for /l %%i in (1,1,!BKCNT!) do call :u_bkmark %%i "!BKN%%i!"
set "UIN="
set /p "UIN=     请输入: "
if "!UIN!"=="" (
    call :u_bkselcount
    call :dlog "备份管理结束：共 !BKCNT! 个，已选 !BKSEL! 个"
    exit /b
)
if /i "!UIN!"=="a" call :u_bkall 1
if /i "!UIN!"=="n" call :u_bkall 0
if not "!UIN!"=="" call :u_bkhandle "!UIN!"
goto :u_bk_manage_loop
:u_step3
if not defined DBG cls
echo.
echo  ==================== 第 3 步 / 共 3 步 ====================
echo   最后确认一次，确认完马上动手。
echo.
echo   即将删除:
call :u_summary
echo.
echo   即将删除的历史备份:
call :u_bksummary
echo.
echo   一定保留: \.agents 跟别的 agent 工具共享、Node.js、npm、pnpm
echo   备份会先落在 %USERPROFILE%\.dsh-backup\，卸载时整体搬到 %USERPROFILE%\.dsh-archive\
echo   删了 dsh 本体会一并取消登录自启。
echo.
set "UIN="
set /p "UIN=     确认请输入 YES，其它键取消: "
if /i "!UIN!"=="YES" goto :u_exec
echo.
echo     已取消，什么都没动。
goto :after


rem ------------------------------------------------------------------
rem  执行
rem ------------------------------------------------------------------


:u_exec
if not defined DBG cls
echo.
echo  ==================== 开始执行 ====================
echo.
echo   1. 停止运行中的实例
call :port_pid
if defined PORT_PID (
    echo      停止 PID !PORT_PID! ...
    call :do_stop
    if not "!KILLFAIL!"=="" (
        echo [DSH] !! 无法安全停止 PID !KILLFAIL!，已取消卸载，未删除数据。
        set "RC=1"
        goto :after
    )
    call :wait_port_free
    call :port_pid
    if defined PORT_PID (
        echo [DSH] !! 端口 %PORT% 仍被占用 ^(PID !PORT_PID!^)，已取消卸载。
        set "RC=1"
        goto :after
    )
)
echo.
echo   2. 备份标记为「备份后删」的项
call :u_backup_marked
if not "!UMARKBKOK!"=="1" (
    echo [DSH] !! 卸载前备份失败，已取消删除操作。
    set "RC=1"
    goto :after
)
echo.
rem     顺序很关键：先删勾选的（按搬家前的真实路径删），再搬剩下的。
rem     反过来的话路径已经变了，删不到，等于没删。
echo   3. 删除勾选的历史备份
call :u_delete_backups
echo.
echo   4. 把剩下的备份搬到 archive，卸载完备份还在
call :u_archive
if not "!UARCHOK!"=="1" (
    echo [DSH] !! 历史备份归档失败，已取消后续删除。
    set "RC=1"
    goto :after
)
echo.
echo   5. 删除各项数据
set "UOP=del"
if not "!T2!"=="0" call :u_item2
if not "!T3!"=="0" call :u_item3
if not "!T4!"=="0" call :u_item4
if not "!T5!"=="0" call :u_item5
if not "!T6!"=="0" call :u_item6
if not "!T7!"=="0" call :u_item7
if not "!T8!"=="0" call :u_item8
if not "!T9!"=="0" call :u_item9
if not "!T10!"=="0" call :u_item10
echo.
echo   6. 卸载 dsh 本体
if "!T1!"=="2" call :u_uninstall_pkg
echo.
echo   7. 取消登录自启
rem     自启文件可能被上面两项同时标记 —— 删一次就够。
rem     删第二次会走「路径不存在」分支，误报成「列表解析有问题」。
if not "!T9!"=="0" call :u_delpath "%AUTOVBS%"
if "!T1!"=="2" if exist "%AUTOVBS%" call :u_delpath "%AUTOVBS%"
if not exist "%AUTOVBS%" echo      已无登录自启。
echo.
echo   8. 清理 npm 缓存
call :u_clean_cache
echo.
echo   ==================== 执行完毕 ====================
if defined UPBK echo   备份在: !UPBK!
echo   想装回来的话，跑菜单 [01] 安装运行环境。
goto :after


rem ------------------------------------------------------------------
rem  子过程：状态显示与切换
rem ------------------------------------------------------------------


:u_mark
set "UST=保留"
if "%~1"=="1" set "UST=备份后删"
if "%~1"=="2" set "UST=直接删"
echo    %~2[!UST!]  %~3
exit /b


rem  三态循环；第二个参数 2 表示只两态（本体备份没意义）
:u_toggle
if "%~2"=="2" (
    if "%~1"=="0" (set "%~1=2") else (set "%~1=0")
    exit /b
)
if "%~1"=="0" (set "%~1=1") else (if "%~1"=="1" (set "%~1=2") else (set "%~1=0"))
exit /b


:u_all
if "%~1"=="1" (
    set "T1=2"
    for %%v in (T2 T3 T4 T5 T6 T7 T8 T9 T10) do set "%%v=1"
) else (
    for %%v in (T1 T2 T3 T4 T5 T6 T7 T8 T9 T10) do set "%%v=0"
)
exit /b


rem ------------------------------------------------------------------
rem  子过程：历史备份的勾选
rem ------------------------------------------------------------------


:u_bkmark
rem  显示勾选状态 + 备份目录名 + 它所在的文件夹
for %%d in ("%~2") do set "UNM=%%~nxd"
for %%d in ("%~2\..") do set "UNP=%%~nxd"
if defined BKF%~1 (
    echo     [X] B%~1   !UNM!   ^(!UNP!^)
) else (
    echo     [ ] B%~1   !UNM!   ^(!UNP!^)
)
exit /b


:u_bktoggle
rem  切换第 %1 项的勾选状态
if defined BKF%~1 (
    set "BKF%~1="
) else (
    set "BKF%~1=1"
)
exit /b


:u_bkall
rem  a = 全选（幂等：按多少次都是全选），n = 全不选
if not "%~1"=="1" (
    for /l %%n in (1,1,50) do set "BKF%%n="
    call :dlog "备份：全部取消勾选"
    exit /b
)
for /l %%n in (1,1,50) do set "BKF%%n=1"
call :u_bkselcount
call :dlog "备份：全选，已选 !BKSEL! 个"
exit /b


:u_bkselcount
rem  数一数当前选了几项（显示、汇总、删除都走这个）
rem  索引变量必须用 for 变量拼名字：!BKN%%i! 才对，
rem  写成「变量名 + 序号」的形式就错了 —— cmd 展开的是名叫 BKN 的变量
rem  （根本不存在，空）+ 序号，结果就变成了 "1" "2"，
rem  这种坑踩过一次 —— 删了半天，删的是空气。
set /a BKSEL=0
for /l %%i in (1,1,!BKCNT!) do (
    if defined BKF%%i set /a BKSEL+=1
)
exit /b
:u_bkhandle
for /l %%n in (1,1,50) do (
    if "%~1"=="%%n" (
        call :u_bktoggle %%n
        exit /b
    )
)
exit /b


:u_bksummary
call :u_bkselcount
if !BKSEL! EQU 0 (
    echo       无
    exit /b
)
for /l %%i in (1,1,!BKCNT!) do (
    if defined BKF%%i echo       - !BKN%%i!
)
exit /b
:u_summary
call :u_sline !T1! "dsh 本体"
call :u_sline !T2! "配置层"
call :u_sline !T3! "登录凭据"
call :u_sline !T4! "会话历史"
call :u_sline !T5! "profile 与已装插件"
call :u_sline !T6! "其它数据"
call :u_sline !T7! "状态与日志"
call :u_sline !T8! "缓存"
call :u_sline !T9! "登录自启"
call :u_sline !T10! "脚本临时文件"
exit /b

:u_sline
if "%~1"=="0" exit /b
if "%~1"=="1" echo       - %~2 ^(先备份再删^)
if "%~1"=="2" echo       - %~2
exit /b


rem ------------------------------------------------------------------
rem  子过程：备份 / 删除各项
rem ------------------------------------------------------------------


:u_item2
call :u_path "%DSH_HOME%\.env"
call :u_path "%DSH_HOME%\cordis.patch.yml"
call :u_path "%DSH_HOME%\AGENTS.md"
call :u_path "%DSH_HOME%\skills"
exit /b

:u_item3
call :u_path "%DSH_HOME%\.credentials.yaml"
call :u_path "%DSH_HOME%\settings.yaml"
exit /b

:u_item4
call :u_path "%DSH_HOME%\sessions"
exit /b

:u_item5
call :u_path "%DSH_HOME%\profiles"
exit /b

:u_item6
call :u_path "%DSH_HOME%\storages"
call :u_path "%DSH_HOME%\attachments"
call :u_path "%DSH_HOME%\dsh-runtimes"
call :u_path "%DSH_HOME%\liveshare"
exit /b

:u_item7
call :u_path "%DSH_HOME%\logs"
call :u_path "%DSH_HOME%\.anonymous-user-id"
call :u_path "%DSH_HOME%\llm-deepseek"
call :u_path "%DSH_HOME%\office-kit"
exit /b

:u_item8
call :u_path "%DSH_HOME%\cache"
call :u_path "%DSH_HOME%\speech-to-text"
exit /b

:u_item9
call :u_path "%AUTOVBS%"
exit /b

:u_item10
rem     脚本临时文件现在放在本次运行专用的临时目录里（%TMPD%），
rem     跟着卸载一起清掉即可。
call :u_path "%TMPD%\hidden.vbs"
exit /b


:u_path
if "!UOP!"=="del" (
    call :u_delpath "%~1"
) else (
    call :u_bkpath "%~1"
)
exit /b


:u_delpath
rem  返回 errorlevel：0 = 删干净了，1 = 还在（占用 / 路径太长 / 权限不够）
rem  普通 cmd 窗口删自己用户目录下的文件是有权限的 —— 真正常见的拦路虎是
rem  路径超过 260 字符、文件被进程占着。所以这里两招一起上：
rem    1 - robocopy /MIR 用一个空目录把内容清空（比 rmdir 抗只读文件）
rem    2 - rd 带 \\?\ 前缀删目录本身（去掉 260 字符长度限制）
rem  删不掉时把真实原因写进调试日志，不闷头说「已删除」。
call :path_exists "%~1"
if errorlevel 1 (
    call :dlog "路径不存在（可能刚删过，或列表解析有问题）: %~1"
    exit /b 2
)
set "UDP=%~1"
for %%b in (\) do set "UBK=%%b"
:udp_trim
rem     ★ 盘符根（C: 或 C:\）**直接拒绝** —— 裁成 C: 之后 rd "\?\C:"
rem       指的是整块盘。判断必须放在裁剪**之前**：先裁再判就晚了，
rem       C:\ 已经被裁成 C: 了。
if "!UDP:~2!"=="" (
    echo      !! 拒绝删除盘根: !UDP!
    call :dlog "拒绝删除盘根: !UDP!"
    exit /b 1
)
rem     去掉结尾那个反斜杠（目录形式 "%UDP%\" 在 robocopy / rd 里不合法）。
rem     ★ 不再用 %%~z 当长度 —— 它取的是**文件大小**（对目录返回 0）。
if not "!UDP:~-1!"=="!UBK!" goto :udp_trim_done
set "UDP=!UDP:~0,-1!"
goto :udp_trim
:udp_trim_done
set "UDLOG=%TMPD%\del.log"
if exist "%UDLOG%" del /q "%UDLOG%" >nul 2>&1
if exist "%UDP%\" (
    rem     ★ 删除前先看目标本身是不是 junction / symlink ——
    rem       robocopy 默认跟随 junction，会顺着链接把「它指向的目录」整个清空；
    rem       而备份目录名是扫出来的，完全可以做成一个 junction。
    set "UDLINK="
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "if((Get-Item -LiteralPath $env:UDP -Force -EA SilentlyContinue).Attributes -band [IO.FileAttributes]::ReparsePoint){'REPARSE'}" 2^>nul`) do set "UDLINK=%%a"
    if defined UDLINK (
        echo      !! 目标是链接点 ^(junction/symlink^)，拒绝清空: !UDP!
        call :dlog "拒绝删除链接点: !UDP!"
        exit /b 1
    )
    if exist "%TMPD%\empty\" rd /s /q "%TMPD%\empty" >nul 2>&1
    mkdir "%TMPD%\empty" >nul 2>&1
    echo      正在删除: %~1 ^(开始 !TIME!^) ...
    robocopy "%TMPD%\empty" "%UDP%" /MIR /XJ /SL /R:1 /W:1 /NFL /NDL /NJH /NP >> "%UDLOG%" 2>&1
    rd /s /q "\\?\%UDP%" >> "%UDLOG%" 2>&1
    echo      删除完成: %~1 ^(结束 !TIME!^)
) else (
    echo      正在删除文件: %~1 ^(开始 !TIME!^) ...
    del /f /q "%UDP%" >> "%UDLOG%" 2>&1
    echo      删除完成: %~1 ^(结束 !TIME!^)
)
call :path_exists "%~1"
if not errorlevel 1 (
    call :dlog "!! 没删掉: %~1"
    call :dlogcat "%UDLOG%"
    exit /b 1
)
exit /b 0
:u_bkpath
rem     UPBK 没建出来就别写 —— 不然会写到盘符根目录去。
if not defined UPBK exit /b 1
call :path_exists "%~1"
if errorlevel 1 exit /b
set "UNM="
for %%d in ("%~1") do set "UNM=%%~nxd"
if not defined UNM exit /b
if exist "%~1\" (
    echo        正在备份 %~1 ^(开始 !TIME!^) ...
    robocopy "%~1" "!UPBK!\!UNM!" /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NP
    echo        完成 %~1 ^(结束 !TIME!^)
    if errorlevel 8 set "BKFAIL=1"
    rem  验货：判据是「东西在不在」，不是退出码（跟 :bk_add 一个口径）
    if not exist "!UPBK!\!UNM!\" set "BKFAIL=1"
) else (
    if not exist "!UPBK!\!UNM!\" mkdir "!UPBK!\!UNM!" >nul 2>&1
    if not exist "!UPBK!\!UNM!\" set "BKFAIL=1"
    copy /y "%~1" "!UPBK!\!UNM!\" >nul 2>&1
    if errorlevel 1 set "BKFAIL=1"
    if not exist "!UPBK!\!UNM!\" set "BKFAIL=1"
)
2>nul >>"!UPBK!\备份说明.txt" echo   %~1  -^>  !UPBK!\!UNM!
exit /b


rem ------------------------------------------------------------------
rem  子过程：备份被标记为「备份后删」的项
rem ------------------------------------------------------------------


:u_backup_marked
set "ANYBK=0"
set "UMARKBKOK=1"
if "!T2!"=="1" set "ANYBK=1"
if "!T3!"=="1" set "ANYBK=1"
if "!T4!"=="1" set "ANYBK=1"
if "!T5!"=="1" set "ANYBK=1"
if "!T6!"=="1" set "ANYBK=1"
if "!T7!"=="1" set "ANYBK=1"
if "!T8!"=="1" set "ANYBK=1"
if "!T9!"=="1" set "ANYBK=1"
if "!T10!"=="1" set "ANYBK=1"
if "!ANYBK!"=="0" (
    echo      没有需要单独备份的项。
    exit /b 0
)
call :bk_start
if not defined UPBK (
    rem  DSH_HOME 压根不存在 = 根本没有东西要备份，
    rem  不该因为「没东西可备」把整个卸载卡死。
    if not exist "%DSH_HOME%\" (
        call :dlog "DSH_HOME 不存在，跳过卸载前备份"
        set "RC=0"
        set "UMARKBKOK=1"
        exit /b 0
    )
    set "UMARKBKOK=0"
    exit /b 1
)
set "BKSCOPE=卸载前单独备份的项"
set "UOP=bk"
if "!T2!"=="1" call :u_item2
if "!T3!"=="1" call :u_item3
if "!T4!"=="1" call :u_item4
if "!T5!"=="1" call :u_item5
if "!T6!"=="1" call :u_item6
if "!T7!"=="1" call :u_item7
if "!T8!"=="1" call :u_item8
if "!T9!"=="1" call :u_item9
if "!T10!"=="1" call :u_item10
set "UOP=del"
call :bk_end
if not "!UPBKOK!"=="1" set "UMARKBKOK=0"
if "!UMARKBKOK!"=="1" exit /b 0
exit /b 1


rem ------------------------------------------------------------------
rem  子过程：把 backup 目录搬到 archive（要活过卸载）
rem ------------------------------------------------------------------


:u_archive
set "UARCHOK=1"
rem  备份目录现在在 %USERPROFILE%\.dsh-backup 下面（不在 DSH_HOME 里面，
rem     免得 robocopy 判成「目标在源里面」的无限递归），
rem     卸载时整体搬到 .dsh-archive，好让备份活过卸载。
if not exist "%USERPROFILE%\.dsh-backup\" exit /b 0
if not exist "%USERPROFILE%\.dsh-archive\" mkdir "%USERPROFILE%\.dsh-archive" >nul 2>&1
if not exist "%USERPROFILE%\.dsh-archive\" (
    set "UARCHOK=0"
    exit /b 1
)
echo      正在把备份搬到 .dsh-archive ^(开始 !TIME!^) ...
robocopy "%USERPROFILE%\.dsh-backup" "%USERPROFILE%\.dsh-archive" /E /XJ /MOVE /R:1 /W:1 /NFL /NDL /NJH /NP
if errorlevel 8 (
    set "UARCHOK=0"
    echo      !! 备份归档未完整完成，原目录仍可能有剩余文件。
    exit /b 1
)
echo      备份已搬到 %USERPROFILE%\.dsh-archive
exit /b 0


rem ------------------------------------------------------------------
rem  子过程：删除勾选的历史备份
rem ------------------------------------------------------------------


:u_delete_backups
call :u_bkselcount
if !BKSEL! EQU 0 (
    echo      （没有勾选任何备份，跳过）
    call :dlog "删除历史备份：没有勾选任何东西，跳过"
    exit /b
)
call :dlog "开始删除勾选的历史备份：共 !BKSEL! 个"
set /a UOK=0
set /a UFAIL=0
for /l %%i in (1,1,!BKCNT!) do (
    if defined BKF%%i (
        call :u_delpath "!BKN%%i!"
        if errorlevel 2 (
            set /a UFAIL+=1
            call :dlog "!! 路径不存在，列表解析有问题: !BKN%%i!"
            echo      !! 路径不存在 ^(列表解析有问题^): !BKN%%i!
        ) else if errorlevel 1 (
            set /a UFAIL+=1
            call :dlog "!! 没删掉: !BKN%%i!"
            echo      !! 没删掉 ^(文件被占用 / 路径太长 / 权限不够^): !BKN%%i!
        ) else (
            set /a UOK+=1
            call :dlog "已删除备份: !BKN%%i!"
            echo      已删除备份: !BKN%%i!
        )
    )
)
call :dlog "删除结束：成功 !UOK! 个，失败 !UFAIL! 个"
if !UOK! GTR 0 echo      共删除 !UOK! 个备份。
if !UFAIL! GTR 0 echo      !! 有 !UFAIL! 个没删掉（路径见上面），可以手工删或重试。
rem     复核：重新列一遍，看还剩几个 —— 直接回答「到底删没删掉」
call :u_bk_scan
call :dlog "复核：现在还剩 !BKCNT! 个历史备份"
echo      复核：现在还剩 !BKCNT! 个历史备份。
exit /b
:u_uninstall_pkg
echo      卸载 dsh 本体 ...
if "!PMGR!"=="pnpm" (
    call pnpm remove -g @deepseek-ai/dsh
) else (
    call npm uninstall -g @deepseek-ai/dsh
)
if errorlevel 1 (
    echo [DSH] !! 卸载失败，可能需要管理员权限。剩下的可以到全局目录手工删。
) else (
    echo      已卸载。
)
exit /b


:u_clean_cache
echo      清理 npm 缓存 ...
call npm cache clean --force
if "!PMGR!"=="pnpm" echo      pnpm store prune 会清掉整个 pnpm store ^(可能影响别的项目^)，脚本不自动跑。
exit /b
:debug
set "DBG=1"
echo.
echo [DSH] 诊断模式：已打开命令回显（echo on）。
echo [DSH] 每条命令执行前会先打印出来 —— 最后停在哪一条，哪条就是出错点。
echo [DSH] 建议用 cmd /k dsh-panel.bat debug 启动，脚本中途挂掉窗口也不会关。
echo [DSH] Ctrl+C 强制退出。
echo.
echo on
goto :menu


rem ===================================================================
rem  自检：逐个跑一遍脚本内部的关键子过程，定位是哪一环出问题
rem ===================================================================


:selftest
echo.
echo  ---------------- 脚本自检 ----------------
echo  [1] 自动探测 dsh 路径
call :resolve_dsh
if "!DSH_MISSING!"=="1" (
    echo      没找到 ^(PATH / npm 全局目录 / pnpm 全局目录都试过了^)
) else (
    echo      dsh   : !DSH_CMD!
    echo      来源 : !DSH_WHERE!
    echo      方式 : !PMGR!
)
echo  [2] 读 dsh 版本号（读 package.json，不执行 dsh）
call :up_version
if defined CURVER (
    echo      版本 : !CURVER!
    echo      来源 : !VERPATH!
) else (
    echo      版本 : 读不到 ^(dsh 装在非标准位置，不影响启停和插件^)
)
echo  [3] 端口探测
call :port_pid
if defined PORT_PID (
    echo      端口 %PORT% 被占用 ^(PID !PORT_PID!^)
) else (
    echo      端口 %PORT% 空闲
)
echo  [4] 菜单输入归一化
set "PICK=01"
call :norm
if "%PICK%"=="1" (
    echo      归一化 OK ^(01 -^> 1^)
) else (
    echo      归一化 异常 ^(得到 %PICK%^)
)
echo  [5] 查 npm dist-tags
call :get_tags
call :dlog "get_tags 已返回: TAGS=!TAGS! latest=!TAG_LATEST!"
if defined TAGS (
    echo      dist-tags : !TAGS!
) else (
    echo      查不到 ^(多半是网络不通，不影响已安装的 dsh^)
)
echo  ----------------------------------------------
echo  自检结束。哪一项异常看上面的提示。
goto :after

rem ===================================================================
rem  环境体检
rem ===================================================================




:doctor
echo.
echo  ---------------- 环境体检 ----------------
if "!IS_ADMIN!"=="1" (
    echo  权限       : 管理员 ^(你其实不需要管理员也能用^)
) else (
    echo  权限       : 普通用户 ^(正常，脚本全程不需要提权^)
)
if "!DSH_MISSING!"=="1" (
    echo  dsh        : !! 找不到 ^(PATH / npm 全局目录 / pnpm 全局目录都试过了^)
    echo              装一个: npm install -g @deepseek-ai/dsh
) else (
    echo  dsh 路径   : %DSH_CMD%
    echo  路径来源   : %DSH_WHERE%
    echo  包管理器   : %PMGR%
)
rem --- 路径体检：dsh 装在哪、数据在哪、profile 在哪，一眼看清 ---
echo  路径体检   :
echo      DSH_HOME   : %DSH_HOME%
if exist "%DSH_HOME%\" (
    echo        存在
) else (
    echo        不存在 ^(启动一次 dsh 就会自动创建^)
)
echo      profile    : %PROFDIR%
if exist "%PROFDIR%\" (
    echo        存在
) else (
    echo        不存在 ^(先启动一次 dsh 就会自动创建^)
)
set "NPMBIN="
for /f "delims=" %%p in ('npm prefix -g 2^>nul') do set "NPMBIN=%%p"
if defined NPMBIN echo      npm prefix : !NPMBIN!
call :up_version
if defined CURVER (
    echo      dsh 版本   : !CURVER!
) else (
    echo      dsh 版本   : 读不到 ^(dsh 装在非标准位置；不影响启停和插件^)
)
if defined DSH_TELEMETRY_DISABLED (
    echo  遥测       : 已彻底关闭 ^(DSH_TELEMETRY_DISABLED^)
) else (
    echo  遥测       : 跟随官方默认 ^(仅在提交反馈时上传^)
)
set "PNPMVER="
for /f "delims=" %%v in ('pnpm --version 2^>nul') do set "PNPMVER=%%v"
if defined PNPMVER (
    echo  pnpm      : !PNPMVER!  ^(正常，插件通道可用^)
) else (
    echo  pnpm      : !! 没装，插件通道用不了，跑菜单 [01] 补齐
)
call :port_pid
if not "!PORT_PID!"=="" (
    echo  端口 %PORT%  : 运行中 ^(PID !PORT_PID!^)
) else (
    echo  端口 %PORT%  : 空闲
)
if exist "%AUTOVBS%" (
    echo  登录自启   : 已开启
) else (
    echo  登录自启   : 未开启
)
rem --- 文件编码自检（关键：必须是 GBK/ANSI，不能是 UTF-8）---
rem     若是 UTF-8，自动在旁边生成一份 ANSI 副本，避免中文被截断成命令
echo  文件编码   :
powershell -NoProfile -Command "$p=$env:SCRIPT; $b=[IO.File]::ReadAllBytes($p); try { $u=New-Object Text.UTF8Encoding($false,$true); $s=$u.GetString($b); if($s -match '[^\x00-\x7F]'){ $dst=Join-Path (Split-Path $p) ((Get-Item $p).BaseName + '-ansi.bat'); [IO.File]::WriteAllBytes($dst, [Text.Encoding]::GetEncoding(936).GetBytes($s)); '  !! 当前是 UTF-8 编码，中文会被截断成命令。' + [Environment]::NewLine + '     已自动生成 ANSI 副本: ' + $dst + [Environment]::NewLine + '     请改用那个副本，或用记事本把本文件另存为 ANSI。' } else { '  纯 ASCII / 已是 ANSI (正常)' } } catch { '  ANSI/GBK (正常)' }" 2>nul
rem --- Mark of the Web 检查 + 自动解封 ---
echo  MOTW 检查   :
powershell -NoProfile -Command "$z=Get-Item -LiteralPath $env:SCRIPT -Stream Zone.Identifier -EA SilentlyContinue; if($z){ '  !! 文件带 Internet 标记，尝试自动解封 ...'; Unblock-File -LiteralPath $env:SCRIPT -EA SilentlyContinue; if(Get-Item -LiteralPath $env:SCRIPT -Stream Zone.Identifier -EA SilentlyContinue){ '  !! 解封失败，请右键文件选属性，勾选「解除锁定」' } else { '  已解封' } } else { '  无标记，正常' }" 2>nul
echo  -----------------------------------------------
goto :after


rem ===================================================================
rem  子过程：定位 dsh 可执行文件
rem    DSH_CMD    : 怎么调用它（用完整的 dsh.cmd 路径最稳）
rem    DSH_DIR    : dsh.cmd 所在目录 -> 顺着它找全局包目录，读版本号用
rem    DSH_MISSING: 没找到就是 1
rem    PMGR       : 包管理器，npm 或 pnpm
rem  注意 where dsh 会同时列出 dsh / dsh.cmd / dsh.ps1，
rem        扩展名那个是给 bash 用的，cmd 只能跑 .cmd，所以只认 .cmd
rem ===================================================================




:resolve_dsh
rem  ★ 自动探测 dsh 装在哪 —— 全自动，使用者不需要做任何配置 ★
rem  探测顺序（谁先存在用谁）：
rem    1. PATH 里的 dsh.cmd               —— 最常见
rem    2. npm 全局目录（npm prefix -g）   —— 自定义 prefix 也认
rem    3. npm root -g 反推 bin 目录
rem    4. pnpm 全局目录（pnpm bin -g）    —— pnpm 装的
rem    5. pnpm root -g 反推 bin 目录
rem    6. 几个系统默认目录兜底
rem  命中哪一条会记在 DSH_WHERE 里，环境体检里能直接看到。
rem  一个都找不到 -> DSH_MISSING=1，界面会写清楚试过哪些地方。
set "DSH_CMD="
set "DSH_DIR="
set "DSH_MISSING=0"
set "DSH_WHERE="
set "PMGR=npm"

rem ---------- 1. PATH 里的 dsh.cmd ----------
for /f "delims=" %%d in ('where dsh 2^>nul') do (
    if /i "%%~xd"==".cmd" if not defined DSH_CMD set "DSH_CMD=%%d"
)
if defined DSH_CMD set "DSH_WHERE=PATH 里的 dsh.cmd"

rem ---------- 2. npm 全局目录（自定义 prefix 也认）----------
if not defined DSH_CMD call :probe_npm_bin
if not defined DSH_CMD call :probe_npm_root

rem ---------- 3. pnpm 全局目录 ----------
if not defined DSH_CMD call :probe_pnpm_bin
if not defined DSH_CMD call :probe_pnpm_root

rem ---------- 4. 系统默认目录兜底 ----------
if not defined DSH_CMD if exist "%APPDATA%\npm\dsh.cmd" (
    set "DSH_CMD=%APPDATA%\npm\dsh.cmd"
    set "DSH_WHERE=默认 npm 目录"
)
if not defined DSH_CMD if exist "%LOCALAPPDATA%\pnpm\dsh.cmd" (
    set "DSH_CMD=%LOCALAPPDATA%\pnpm\dsh.cmd"
    set "DSH_WHERE=默认 pnpm 目录"
)
if not defined DSH_CMD if exist "%ProgramFiles%\nodejs\dsh.cmd" (
    set "DSH_CMD=%ProgramFiles%\nodejs\dsh.cmd"
    set "DSH_WHERE=系统级 nodejs 目录"
)

rem ---------- 收尾 ----------
if not defined DSH_CMD (
    set "DSH_MISSING=1"
    set "DSH_WHERE=没找到 ^(PATH / npm 全局目录 / pnpm 全局目录都试过了^)"
    exit /b
)
for %%d in ("%DSH_CMD%") do set "DSH_DIR=%%~dpd"
rem 路径里带 pnpm 就算 pnpm 装的
set "TMPCHK=%DSH_CMD:pnpm=x%"
if not "%TMPCHK%"=="%DSH_CMD%" set "PMGR=pnpm"
exit /b


rem ===================================================================
rem  子过程：在 npm 全局目录里找 dsh.cmd
rem ===================================================================


:probe_npm_bin
set "PROBE_DIR="
for /f "delims=" %%p in ('npm prefix -g 2^>nul') do set "PROBE_DIR=%%p"
if not defined PROBE_DIR exit /b
if not exist "!PROBE_DIR!\dsh.cmd" exit /b
set "DSH_CMD=!PROBE_DIR!\dsh.cmd"
set "DSH_WHERE=npm 全局目录"
set "PMGR=npm"
exit /b


rem ===================================================================
rem  子过程：从 npm root -g 反推 bin 目录
rem ===================================================================


:probe_npm_root
set "PROBE_DIR="
for /f "delims=" %%d in ('npm root -g 2^>nul') do set "PROBE_DIR=%%d"
if not defined PROBE_DIR exit /b
if not exist "!PROBE_DIR!\..\dsh.cmd" exit /b
set "DSH_CMD=!PROBE_DIR!\..\dsh.cmd"
set "DSH_WHERE=npm 全局目录"
set "PMGR=npm"
exit /b


rem ===================================================================
rem  子过程：在 pnpm 全局 bin 目录里找 dsh.cmd
rem ===================================================================


:probe_pnpm_bin
set "PROBE_DIR="
for /f "usebackq delims=" %%p in (`pnpm bin -g 2^>nul`) do set "PROBE_DIR=%%p"
if not defined PROBE_DIR exit /b
if not exist "!PROBE_DIR!\dsh.cmd" exit /b
set "DSH_CMD=!PROBE_DIR!\dsh.cmd"
set "DSH_WHERE=pnpm 全局目录"
set "PMGR=pnpm"
exit /b


rem ===================================================================
rem  子过程：从 pnpm root -g 反推 bin 目录
rem     pnpm 布局: <PNPM_HOME>\global\5\node_modules  <- 包在这
rem                <PNPM_HOME>\dsh.cmd                        <- 命令在这
rem ===================================================================


:probe_pnpm_root
set "PROBE_DIR="
for /f "usebackq delims=" %%d in (`pnpm root -g 2^>nul`) do set "PROBE_DIR=%%d"
if not defined PROBE_DIR exit /b
if not exist "!PROBE_DIR!\..\..\..\dsh.cmd" exit /b
set "DSH_CMD=!PROBE_DIR!\..\..\..\dsh.cmd"
set "DSH_WHERE=pnpm 全局目录"
set "PMGR=pnpm"
exit /b
rem ===================================================================
rem  子过程：查 npm 上的 dist-tags
rem    TAG_LATEST : latest 标签指向的版本（稳定线）
rem    TAG_NEXT   : next   标签指向的版本（最新）
rem    查不到就留空（多半是网络不通）
rem ===================================================================




rem ===================================================================
rem  子过程：查 npm 上的 dist-tags
rem    TAG_LATEST : latest 标签指向的版本（稳定线）
rem    TAG_NEXT   : next   标签指向的版本（最新）
rem    TAG_ALPHA  : alpha  标签指向的版本（更新的预发布）
rem    TAGS       : 有值 = 查到了
rem  查不到就留空 —— 上层会提示「查不到」，用户仍可手输版本号继续
rem ===================================================================


:get_tags
rem  一次性把 npm 上的全部 dist-tags 读出来。
rem  注意：latest 和 next 不一定不同 —— 官方随时可能把两者指向同一个版本，
rem  真正更新的预发布可能挂在 alpha 这类标签上，所以这里不写死任何标签。
rem
rem  查询走两条路，谁先通用谁，而且两条路都不会无限期挂着：
rem    路线 A：curl 直问 registry 的 dist-tags 接口
rem            --max-time 是硬上限，registry 再慢也只等 20 秒
rem    路线 B：npm dist-tag ls
rem            npm 的代理和镜像源配置这条全都认，但它自己不带超时，
rem            所以外面套一层 PowerShell 硬超时，25 秒不回来就强杀整棵进程树
rem
rem  之前这里是裸 npm，什么都没带：没 call、没超时、输出还重定向到文件，
rem  网络一抖就无限期挂着，屏幕上又是一个字都不打印 —— 看着就是「卡住」。
set "TAGS="
set "TAG_LATEST="
set "TAG_NEXT="
set "TAG_ALPHA="
set "TGOK=0"
set "TGREG="
set "TGLOG=%TMPD%\tags.log"
set "TGJSON=%TMPD%\tags.json"
set "TGERR=%TMPD%\tags.err"
if not exist "%TGLOG%" 2>nul 2>nul type nul > "%TGLOG%"
echo        正在查 npm 上的版本信息 ^(最多等 45 秒^) ...

rem     registry 地址只读本地 .npmrc，不联网，不会卡。
rem     拿不到就用官方默认源，路线 A 照样能查。
for /f "delims=" %%r in ('npm config get registry 2^>nul') do set "TGREG=%%r"
if not defined TGREG set "TGREG=https://registry.npmjs.org/"
if "!TGREG:~-1!"=="/" set "TGREG=!TGREG:~0,-1!"
rem     ★ registry 必须是 https —— 明文 http 会让「版本标签」被中间人替换，
rem       而标签直接决定装哪一个包（见 :u_run_install）。
rem       这里宁可查不到版本，也不让标签在半路上被人换掉。
set "TGSKIP="
if /i not "!TGREG:~0,8!"=="https://" (
    echo [DSH] !! 当前 npm registry 不是 https: "!TGREG!"
    echo        已跳过在线查版本 ^(标签可能被中间人改写^)。
    echo        建议改成: npm config set registry https://registry.npmjs.org
    call :dlog "registry 不是 https，跳过在线查版本: !TGREG!"
    set "TGREG="
    set "TGSKIP=1"
)
if defined TGSKIP exit /b
call :dlog "查 dist-tags，registry = !TGREG!"

rem ---------- 路线 A：curl 直查 ----------
where curl.exe >nul 2>&1
if not errorlevel 1 call :tg_curl

rem ---------- 路线 B：npm dist-tag ls ----------
if "!TGOK!"=="0" call :tg_npm

rem ---------- 解析 ----------
for /f "usebackq tokens=1,2 delims=: " %%a in (`type "%TGLOG%"`) do (
    if /i "%%a"=="latest" set "TAG_LATEST=%%b"
    if /i "%%a"=="next" set "TAG_NEXT=%%b"
    if /i "%%a"=="alpha" set "TAG_ALPHA=%%b"
)
if defined TAG_LATEST set "TAGS=1"
call :dlog "dist-tags 解析结果: latest=!TAG_LATEST! next=!TAG_NEXT! alpha=!TAG_ALPHA!"
call :dlog "--- dist-tags 原始输出 ---"
call :dlogcat "%TGLOG%"
call :dlog "dist-tags 查询结束: TGOK=!TGOK! TAGS=!TAGS!"
exit /b
rem ===================================================================
rem  子过程：路线 A —— 用 curl 直接问 registry 要 dist-tags
rem    出参 : TGOK=1 表示查到；TGLOG 里是「标签: 版本号」的纯文本
rem ===================================================================


:tg_curl
if not defined TGREG exit /b
set "TGURL=!TGREG!/-/package/@deepseek-ai/dsh/dist-tags"
2>nul type nul > "!TGJSON!"
call :dlog "curl 查询 dist-tags: !TGURL!"
curl.exe -sS -L --proto "=https" --connect-timeout 8 --max-time 20 -H "Accept: application/json" "!TGURL!" -o "!TGJSON!" 2>"!TGERR!"
if errorlevel 1 (
    call :dlog "curl 查询失败，退出码 !errorlevel!"
    call :dlogcat "!TGERR!"
    exit /b
)
if not exist "!TGJSON!" exit /b
rem     把 JSON 里的 latest / next / alpha 摘出来，写成「标签: 版本号」纯文本 ——
rem     跟 npm dist-tag ls 的输出格式一样，后面就能用同一套解析
rem     JS 里刻意不写感叹号 —— 本脚本开了延迟展开，感叹号会被吃掉
node -e "var fs=require('fs');var s='';try{s=fs.readFileSync(process.argv[1],'utf8')}catch(e){process.exit(2)}var o=null;try{o=JSON.parse(s)}catch(e){process.exit(3)}if(typeof o==='object'&&o===null)process.exit(4);var L=[];if(o.latest)L.push('latest: '+o.latest);if(o.next)L.push('next: '+o.next);if(o.alpha)L.push('alpha: '+o.alpha);if(L.length===0)process.exit(5);process.stdout.write(L.join('\n'))" "!TGJSON!" > "!TGLOG!" 2>&1
if errorlevel 1 (
    call :dlog "dist-tags 的 JSON 解析失败，原始内容："
    call :dlogcat "!TGJSON!"
    exit /b
)
set "TGOK=1"
exit /b
rem ===================================================================
rem  子过程：路线 B —— npm dist-tag ls，外面套一层 PowerShell 硬超时
rem    出参 : TGOK=1 表示查到
rem  npm 自己不带超时，registry 一慢就无限期等；所以用 Start-Process 起它，
rem  再用 WaitForExit 计时，25 秒不回来就 taskkill 掉整棵进程树。
rem ===================================================================


:tg_npm
set "TGNOUT=%TMPD%\tags-npm.log"
set "TGNERR=%TMPD%\tags-npm.err"
set "TGPS=%TMPD%\tags-ps.log"
set "TGTF=%TMPD%\tags-timeout.txt"
2>nul type nul > "%TGLOG%"
if exist "%TGTF%" del /q "%TGTF%" 2>nul
call :dlog "改用 npm dist-tag ls，硬超时 25 秒 ..."
rem     末尾的 < nul 是为了万一 npm 想读标准输入，直接给 EOF，
rem     不会挂在那儿等键盘
powershell -NoProfile -Command "$p=Start-Process -FilePath $env:ComSpec -ArgumentList '/c','call npm dist-tag ls @deepseek-ai/dsh --fetch-timeout=15000 --fetch-retries=0' -NoNewWindow -PassThru -RedirectStandardOutput '%TGNOUT%' -RedirectStandardError '%TGNERR%'; if(-not $p.WaitForExit(25000)){ taskkill /PID $p.Id /T /F | Out-Null; 'TIMEOUT' | Out-File -LiteralPath '%TGTF%'; exit 124 }; exit $p.ExitCode" > "%TGPS%" 2>&1 < nul
if exist "%TGTF%" (
    call :dlog "npm dist-tag ls 超时 25 秒，已经强杀"
    call :dlogcat "%TGNERR%"
    exit /b
)
call :dlog "--- npm dist-tag ls 原始输出 ---"
call :dlogcat "%TGNOUT%"
call :dlogcat "%TGNERR%"
set "TGANY=0"
if not exist "%TGNOUT%" exit /b
for /f "usebackq delims=" %%x in (`type "%TGNOUT%"`) do set "TGANY=1"
if "!TGANY!"=="0" (
    call :dlog "npm dist-tag ls 没有输出"
    exit /b
)
type "%TGNOUT%" > "%TGLOG%"
set "TGOK=1"
exit /b
rem ===================================================================
rem  子过程：按端口精确结束 dsh 进程（/T 连子进程一起收）
rem ===================================================================






rem ===================================================================
rem  子过程：比较两个版本号
rem    入参 : %1 = 基准版本（当前版本），%2 = 候选版本
rem    出参 : VERREL = newer / older / same / diff
rem      newer 候选比当前新，older 候选比当前旧，same 完全相同，
rem      diff  主版本号相同但预发布标识不同 —— 这种不硬判大小，交给用户看
rem    说明 : 交给 node 做，cmd 里没法可靠比较 semver，尤其是预发布标识符
rem           JS 里刻意不用感叹号 —— 本脚本开了延迟展开，感叹号会被吃掉
rem ===================================================================


:ver_cmp
rem     命令不放进 for /f 的 in 子句 —— 括号多的时候 cmd 解析 in 子句容易出岔子，
rem     而且那样 stderr 也抓不到。改成先重定向到文件再读，顺带把错误记进日志。
set "VERREL=unknown"
if "%~1"=="" exit /b
if "%~2"=="" exit /b
set "VCTMP=%TMPD%\vercmp.txt"
node -e "var f=function(v){var m=String(v).replace(/^v/,'').split('-'),a=m[0].split('.');return{a:[+a[0]||0,+a[1]||0,+a[2]||0],p:m.slice(1).join('-')}},x=f(process.argv[1]),y=f(process.argv[2]),c=(x.a[0]-y.a[0])||(x.a[1]-y.a[1])||(x.a[2]-y.a[2]);console.log(c>0?'older':(c<0?'newer':(x.p===y.p?'same':(x.p===''?'older':(y.p===''?'newer':'diff')))))" -- "%~1" "%~2" > "%VCTMP%" 2>&1
for /f "usebackq delims=" %%r in (`type "%VCTMP%"`) do set "VERREL=%%r"
if "!VERREL!"=="unknown" call :dlogcat "%VCTMP%"
exit /b


rem ===================================================================
rem  子过程：显示一个渠道、它的版本号，以及和当前版本的关系
rem    入参 : %1 = 序号，%2 = 标签名，%3 = 版本号（可为空），%4 = 渠道说明
rem    依赖 : OLDVER（当前版本，可为空 —— 空的时候不显示关系）
rem ===================================================================


:show_tag
if "%~3"=="" (
    echo         [%~1] %~2  ---  查不到 ^(网络不通？^)
    exit /b
)
set "VERREL="
set "VREL="
if defined OLDVER call :ver_cmp "%OLDVER%" "%~3"
if "!VERREL!"=="same"  set "VREL=   ← 与当前相同"
if "!VERREL!"=="newer" set "VREL=   ← 有新版本"
if "!VERREL!"=="older" set "VREL=   ← 比当前旧"
if "!VERREL!"=="diff"  set "VREL=   ← 同主版本，预发布不同"
echo         [%~1] %~2  %~3   %~4!VREL!
exit /b


rem ===================================================================
rem  子过程：统一的渠道选择界面（安装和更新共用）
rem    入参 : 无（读全局 TAG_LATEST / TAG_NEXT / TAG_ALPHA / OLDVER / UPCH）
rem    出参 : UPCH = 确定的渠道名或版本号，PICKOK = 1 表示拿到可用版本
rem    说明 : UPCH 已经有值（命令行传进来的）就直接用，但仍然把版本列出来
rem ===================================================================


:pick_channel
set "PICKOK=0"
set "PICKCANCEL=0"
call :get_tags
call :dlog "get_tags 已返回: TAGS=!TAGS! latest=!TAG_LATEST!"
echo.
echo       可选渠道:
call :show_tag 1 "latest" "!TAG_LATEST!" "稳定线"
call :show_tag 2 "next"   "!TAG_NEXT!"   "预发布通道"
call :show_tag 3 "alpha"  "!TAG_ALPHA!"  "更新的预发布"
echo        [4] 手动输入具体版本号
echo.
if not defined TAGS (
    echo       !! 查不到 npm 上的版本信息 ^(查询超时或 registry 不通^)。
    echo          不影响更新 —— 直接回车即可，npm 会自己去解析标签；
    echo          也可以选 [4] 手写版本号。
    echo          若 npm 需要代理才能访问 registry，记得设好 HTTP_PROXY /
    echo          HTTPS_PROXY，否则装的时候同样会失败。
    echo          详细过程见调试日志: "%LOGFILE%"
    echo.
)
rem     命令行传了渠道/版本号就直接用（比如 dsh-panel.bat update alpha）
if not "!UPCH!"=="" goto :pick_channel_check
rem     序号和版本号必须分开处理 —— 只认 1/2/3/4，
rem     其它输入一律当无效重问，绝不会被当成版本号去下载。
:pick_channel_ask
set "UPIN="
set /p "UPIN=     请输入序号（直接回车 = 1，Q = 取消）: "
call :dlog "用户输入序号: !UPIN!"
rem     Q / C = 取消 —— 一个字节都不动
if /i "!UPIN!"=="q" goto :pick_channel_cancel
if /i "!UPIN!"=="c" goto :pick_channel_cancel
if "!UPIN!"=="" set "UPIN=1"
set "UPMAP=0"
if "!UPIN!"=="1" set "UPMAP=1"
if "!UPIN!"=="2" set "UPMAP=2"
if "!UPIN!"=="3" set "UPMAP=3"
if "!UPIN!"=="4" set "UPMAP=4"
if "!UPMAP!"=="0" (
    echo       !! 只能输入 1 / 2 / 3 / 4 ^(其它输入不会被当成版本号；Q = 取消^)
    goto :pick_channel_ask
)
rem     查不到具体版本号时回退成「标签名」—— @latest / @next / @alpha 对 npm
rem     都是合法的安装目标，npm 自己会解析。这样网络查不到版本号也照样能更新。
if "!UPMAP!"=="1" (
    if defined TAG_LATEST (set "UPCH=!TAG_LATEST!") else (set "UPCH=latest")
)
if "!UPMAP!"=="2" (
    if defined TAG_NEXT (set "UPCH=!TAG_NEXT!") else (set "UPCH=next")
)
if "!UPMAP!"=="3" (
    if defined TAG_ALPHA (set "UPCH=!TAG_ALPHA!") else (set "UPCH=alpha")
)
if "!UPMAP!"=="4" (
    set "UPCH="
    set /p "UPCH=     请输入具体版本号（如 0.2.2-rc.5）: "
    if "!UPCH!"=="" (
        echo       !! 没输入版本号，重新选。
        goto :pick_channel_ask
    )
)
goto :pick_channel_check


:pick_channel_cancel
rem     用户明确要取消 —— 什么都不动，直接回菜单
set "PICKCANCEL=1"
set "PICKOK=0"
set "UPCH="
call :dlog "用户取消：本次不更新"
exit /b

:pick_channel_check
set "PICKOK=1"
exit /b
:do_stop
set "KILLFAIL="
set "KILLREASON="
call :port_pid
if not defined PORT_PID exit /b 0
call :is_dsh_pid
if not "!IS_DSH_PID!"=="1" (
    set "KILLFAIL=!PORT_PID!"
    set "KILLREASON=NOT_DSH"
    exit /b 1
)
taskkill /PID !PORT_PID! /T /F >nul 2>&1
if errorlevel 1 (
    set "KILLFAIL=!PORT_PID!"
    set "KILLREASON=TASKKILL_FAILED"
    exit /b 1
)
rem     停掉了就把状态文件删掉 —— 留着只是个陈旧的 PID，
rem     以后 PID 被复用的时候会误导人。
if exist "%DSHPIDFILE%" del /f /q "%DSHPIDFILE%" >nul 2>&1
exit /b 0
rem ===================================================================
rem  子过程：等待端口释放（最多 10 秒）
rem ===================================================================




:wait_port_free
for /l %%i in (1,1,10) do (
    call :port_pid
    if "!PORT_PID!"=="" exit /b
    timeout /t 1 /nobreak >nul 2>&1 || ping -n 2 127.0.0.1 >nul 2>&1
)
exit /b
rem ===================================================================
rem  子过程：取监听 %PORT% 的进程 PID
rem ===================================================================




:port_pid
set "PORT_PID="
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":%PORT% " ^| findstr "LISTENING"') do if not defined PORT_PID set "PORT_PID=%%p"
exit /b

:is_dsh_pid
rem  确认端口上的进程确实是 dsh —— 认不出来就当不是，绝不误杀别的程序。
rem  注意：PowerShell 的输出要先落到临时文件再读回来 ——
rem  for/f 的 in 子句是子 cmd 执行的，那个子 cmd 不开延迟展开，
rem  in 子句里的感叹号变量根本不会被展开（原样传给 PowerShell，
rem  进程就匹配不到，端口身份会永远判定失败）。
rem
rem  性能：菜单每重画一次都会调这里，所以同一进程内加了缓存 ——
rem    同一个 PID 只查一次（进程换了才会重查）。
rem  安全：跨进程的 PID 状态文件只留给人看，不参与身份判定 ——
rem    PID 会被系统回收复用，文件名又是可预测的固定名，
rem    拿它当证据会有误杀无关进程的风险。
set "IS_DSH_PID=0"
if not defined PORT_PID exit /b 1
if defined ISDPID_CACHE if "!ISDPID_CACHE!"=="!PORT_PID!" (
    set "IS_DSH_PID=!ISDPID_OK!"
    exit /b 0
)
rem     跨进程的 PID 状态文件**不**用来判定身份 —— 只认下面这次
rem     实打实的命令行核对，认不出来就当不是，绝不误杀别的程序。
set "ISDP=%TMPD%\isdpid.txt"
powershell -NoProfile -Command "$p=Get-CimInstance Win32_Process -Filter 'ProcessId = %PORT_PID%' -ErrorAction SilentlyContinue; if($p -and $p.Name -ieq 'node.exe' -and $p.CommandLine -match '(?i)@deepseek-ai(\\|/|\+)dsh'){'1'}" > "%ISDP%" 2>nul
for /f "usebackq delims=" %%v in (`type "%ISDP%"`) do set "IS_DSH_PID=%%v"
set "ISDPID_CACHE=!PORT_PID!"
set "ISDPID_OK=!IS_DSH_PID!"
if "!IS_DSH_PID!"=="1" exit /b 0
exit /b 1


:get_url
rem  官方启动时打印的是 dsh web: 这一行，根 URL 带进程 token ——
rem  优先精确匹配它，匹配不到再退回扫含 token= 的 URL。
set "LASTURL="
for /f "usebackq delims=" %%u in (`powershell -NoProfile -Command "$c=Get-Content -LiteralPath $env:LOG -Raw -Encoding UTF8 -EA SilentlyContinue; if($c){ $m=[regex]::Matches($c,'dsh web:\s*(http://\S+)'); if($m.Count -gt 0){ $m[$m.Count-1].Groups[1].Value } else { $n=[regex]::Matches($c,'http://\S*token=\S*'); if($n.Count -gt 0){ $n[$n.Count-1].Value } } }"`) do set "LASTURL=%%u"
exit /b
rem ===================================================================
rem  子过程：归一化菜单输入，去掉前导零
rem    "01" / "001" 与 "1" 等价；"0" / "00" 保持 "0"
rem    英文别名不以 0 开头，不受影响
rem ===================================================================




:norm


:norm_loop
if "%PICK%"=="" exit /b
if "%PICK%"=="0" exit /b
if not "%PICK:~0,1%"=="0" exit /b
rem     剩下那段也得是数字 —— "0abc" 不能被截成 "abc"，
rem     否则一个非法输入会被悄悄当成另一个合法选项。
rem     写到临时文件里用 findstr 判：别用 for /f 直接吃用户输入，
rem     输入里带引号的话 cmd 会把它当成要执行的命令。
rem     前面加个 x 前缀：万一内容为空，提示也不会退化成 set /p "="
rem     （cmd 会把等号后的东西当变量名，空提示会报「命令语法不正确」）。
2>nul >"%TMPD%\pick.txt" <nul set /p "=x!PICK:~1!"
findstr /r /c:"^x[0-9]*$" "%TMPD%\pick.txt" >nul 2>&1
if errorlevel 1 exit /b
set "PICK=%PICK:~1%"
goto :norm_loop
rem ===================================================================
rem  收尾：菜单模式下回到菜单，命令行模式下按 RC 退出
rem ===================================================================




:after
call :dlog "--- 收尾 ---"
call :dlog "RC=%RC%  OLDVER=%OLDVER%  NEWVER=%NEWVER%  CURVER=%CURVER%  UPCH=%UPCH%  UPDONE=%UPDONE%  UPDIAG=%UPDIAG%  UPFIX=%UPFIX%"
call :dlog "--- npm 安装原始日志 ---"
call :dlogcat "%UPLOG%"
if defined LOGFILE echo   日志文件: "%LOGFILE%"
if "%INMENU%"=="1" (
    echo.
    echo  -----------------------------------------------
    rem     ★ 说清楚在等什么 —— 连着几次「按任意键」很容易被当成卡死（文档 D-41）
    echo  (按任意键回到菜单 ...)
    pause >nul
    goto :menu
)
call :cleanup
exit /b %RC%


rem ===================================================================
rem  子过程：收尾清理
rem    还原代码页（chcp 改的是整个控制台窗口）、删掉本次运行的临时目录。
rem    菜单模式下什么都不做 —— 还在继续打印中文，代码页换回去就全是乱码；
rem    临时目录删了，后面的动作也没地方写文件了。
rem ===================================================================


:cleanup
if "%INMENU%"=="1" exit /b
if defined OLDCP chcp %OLDCP% >nul 2>&1
if defined TMPD if exist "%TMPD%\" rd /s /q "%TMPD%" >nul 2>&1
exit /b
