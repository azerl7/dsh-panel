@echo off
chcp 936 >nul
echo.
setlocal EnableDelayedExpansion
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
rem  直接运行（双击）→ 进入交互式菜单
rem  也可带子命令： start / restart / stop / status / url / pid / wait / log
rem                autostart / noautostart / doctor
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
set "VBS=%TEMP%\dsh-panel-hidden.vbs"
set "PORT=3080"
set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"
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
rem     想跟随官方默认：把下面这行改成 set "DSH_TELEMETRY_MODE=FEEDBACK_ONLY"
if not defined DSH_TELEMETRY_MODE if not defined DSH_TELEMETRY_DISABLED set "DSH_TELEMETRY_DISABLED=1"

rem ---------- 当前是否以管理员身份运行（仅用于诊断提示）----------
set "IS_ADMIN=0"
net session >nul 2>&1 && set "IS_ADMIN=1"

rem ---------- 定位 dsh（装之前就找不到也没关系，其它功能照常用）----------
call :resolve_dsh

rem ---------- 参数分发 ----------
rem  无参 -> 交互式菜单；带子命令 -> 直接执行。顺序与菜单显示一致。
if "%~1"=="" goto :menu
if /i "%~1"=="__run__"     goto :run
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

rem ===================================================================
rem  子进程：真正跑 dsh 的地方（被 wscript 隐藏拉起）
rem  这个 cmd 是隐藏的，任务管理器里能看到它，那不是"窗口"
rem ===================================================================




:run
rem  这里故意不加 call：dsh.cmd 是个 .bat，不加 call 时控制权就交给它，
rem  本来就是我们要的效果 —— 这个隐藏 cmd 会一直挂着当 dsh 服务的宿主，
rem  dsh 退出时它也跟着结束，不留孤儿进程。
chcp 936 >nul
cd /d "%~dp0"
"%DSH_CMD%" web --no-open --port %PORT% > "%LOG%" 2>&1
exit /b
rem ===================================================================
rem  交互式菜单
rem ===================================================================




:menu
set "INMENU=1"
call :port_pid
if not "!PORT_PID!"=="" (set "RUNSTATE=运行中 ^(PID !PORT_PID!^)") else (set "RUNSTATE=未运行")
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
set /p "PICK=     请输入编号后回车（01 或 1 都行）: "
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
exit /b


:m_open
call :url
if errorlevel 1 (
    echo [DSH] 没拿到启动地址，服务可能没在跑。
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
if not defined NODEVER (
    echo [DSH] !! 找不到 node。
    echo       下载: https://nodejs.org/
    goto :after
)
set "NODEREQ="
for /f "delims=" %%e in ('npm view @deepseek-ai/dsh engines.node --fetch-timeout=15000 --fetch-retries=0 2^>nul') do set "NODEREQ=%%e"
echo       Node 版本: !NODEVER!
if defined NODEREQ echo       dsh 要求  : !NODEREQ!
set "NODEOK=1"
set "NMAJ="
for /f "tokens=1 delims=." %%m in ('node -p "process.versions.node" 2^>nul') do set "NMAJ=%%m"
if defined NMAJ if !NMAJ! LSS 20 set "NODEOK=0"
if not "!NODEOK!"=="1" (
    echo [DSH] !! Node 版本太老，dsh 跑不起来。
    echo       当前: !NODEVER!
    echo       要求: !NODEREQ!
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
if "!NEEDDSH!"=="1" call :do_install_dsh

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


:do_install_dsh
call :pick_channel
if "!PICKOK!"=="0" (
    set "RC=1"
    exit /b 1
)
echo       目标     : @deepseek-ai/dsh@!UPCH!
echo.
echo [DSH] 开始安装，网络慢的话耐心等 ...
call npm install -g --engine-strict @deepseek-ai/dsh@!UPCH!
if errorlevel 1 (
    echo.
    echo [DSH] !! 安装失败。常见原因：
    echo        - 网络/镜像源不通: npm config set registry https://registry.npmjs.org
    echo        - 全局目录没写权限（见上面提示）
    echo        - Node 版本不够（见上面检查）
    echo        - npm 自己抽风: npm cache clean --force 之后重试
    set "RC=1"
    exit /b 1
)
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
echo.
echo  ==================== 备份 ====================
echo   DSH_HOME : %DSH_HOME%
echo   备份目录 : %DSH_HOME%\backup\<时间戳>
echo.
echo   [1] 全量备份整个 DSH_HOME        推荐
echo   [2] 只备份配置 + 凭据            最小最快
echo   [3] 只备份配置 + 凭据 + 会话历史  会话最占地方
echo   [0] 返回
set "UIN="
set /p "UIN=     请输入: "
if "!UIN!"=="1" goto :bk_all
if "!UIN!"=="2" goto :bk_key
if "!UIN!"=="3" goto :bk_key2
goto :after


rem ------------------------------------------------------------------
rem  全量备份
rem ------------------------------------------------------------------


:bk_all
echo.
echo   正在全量备份 DSH_HOME ...
call :bk_start
if not defined UPBK goto :after
set "BKSCOPE=全量 DSH_HOME"
rem  备份目录本身和 cache 要排除，否则会套娃、也会白占地方
robocopy "%DSH_HOME%" "!UPBK!\dsh-home" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XD "%DSH_HOME%\backup" "%DSH_HOME%\cache" >nul 2>&1
rem  关键小文件单独再放一份到备份根目录，方便一眼找到
for %%f in (settings.yaml .credentials.yaml .env) do (
    if exist "%DSH_HOME%\%%f" copy /y "%DSH_HOME%\%%f" "!UPBK!\" >nul 2>&1
)
call :bk_end
goto :after


rem ------------------------------------------------------------------
rem  只备份配置 + 凭据
rem ------------------------------------------------------------------


:bk_key
echo.
echo   正在备份配置 + 凭据 ...
call :bk_start
if not defined UPBK goto :after
set "BKSCOPE=配置 + 凭据"
call :bk_add "%DSH_HOME%\.env" "配置"
call :bk_add "%DSH_HOME%\cordis.patch.yml" "配置"
call :bk_add "%DSH_HOME%\AGENTS.md" "配置"
call :bk_add "%DSH_HOME%\skills" "配置"
call :bk_add "%DSH_HOME%\.credentials.yaml" "凭据"
call :bk_add "%DSH_HOME%\settings.yaml" "凭据"
call :bk_end
goto :after


rem ------------------------------------------------------------------
rem  只备份配置 + 凭据 + 会话历史
rem ------------------------------------------------------------------


:bk_key2
echo.
echo   正在备份配置 + 凭据 + 会话历史 ...
call :bk_start
if not defined UPBK goto :after
set "BKSCOPE=配置 + 凭据 + 会话历史"
call :bk_add "%DSH_HOME%\.env" "配置"
call :bk_add "%DSH_HOME%\cordis.patch.yml" "配置"
call :bk_add "%DSH_HOME%\AGENTS.md" "配置"
call :bk_add "%DSH_HOME%\skills" "配置"
call :bk_add "%DSH_HOME%\.credentials.yaml" "凭据"
call :bk_add "%DSH_HOME%\settings.yaml" "凭据"
call :bk_add "%DSH_HOME%\sessions" "会话历史"
call :bk_end
goto :after


rem ------------------------------------------------------------------
rem  备份子过程：新建一个备份目录
rem ------------------------------------------------------------------


:bk_start
set "UPBK="
set "UPTS="
for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "UPTS=%%t"
if not defined UPTS set "UPTS=manual"
set "UPBK=%DSH_HOME%\backup\!UPTS!-%RANDOM%"
mkdir "!UPBK!" >nul 2>&1
if not exist "!UPBK!" (
    echo [DSH] !! 备份目录建不出来: !UPBK!
    set "RC=1"
    exit /b
)
set "UPBKOK=1"
echo       备份目录: !UPBK!
exit /b


rem ------------------------------------------------------------------
rem  备份子过程：把一个路径加进当前备份
rem ------------------------------------------------------------------


:bk_add
if not exist "%~1" exit /b
if exist "%~1\" (
    robocopy "%~1" "!UPBK!\~2" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP >nul 2>&1
) else (
    if not exist "!UPBK!\~2" mkdir "!UPBK!\~2" >nul 2>&1
    copy /y "%~1" "!UPBK!\~2\" >nul 2>&1
)
exit /b


rem ------------------------------------------------------------------
rem  备份子过程：写说明 + 打印回滚命令
rem ------------------------------------------------------------------


:bk_end
if not defined UPBK exit /b
> "!UPBK!\备份说明.txt" echo dsh-panel.bat 备份
>> "!UPBK!\备份说明.txt" echo 时间: !UPTS!
>> "!UPBK!\备份说明.txt" echo DSH_HOME: %DSH_HOME%
>> "!UPBK!\备份说明.txt" echo 范围: !BKSCOPE!
echo.
echo   备份完成: !UPBK!
echo   回滚命令:
echo     robocopy "!UPBK!" "%DSH_HOME%" /E /R:1 /W:1
exit /b
:start
echo.
if "%DSH_MISSING%"=="1" (
    echo [DSH] 找不到 dsh 命令。
    echo       请先执行:  npm install -g @deepseek-ai/dsh
    echo       然后重开一个 cmd 窗口再运行本脚本。
    set "RC=1"
    goto :after
)

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" >nul 2>&1

rem --- 端口已被占用 = 已经在跑 ---
call :port_pid
if not "!PORT_PID!"=="" (
    echo [DSH] 端口 %PORT% 已被占用 ^(PID !PORT_PID!^)，服务已在运行，跳过启动。
    echo       要强制重启请选菜单 [4] 重启。
    goto :open
)

goto :launch
rem ===================================================================
rem  重启：停掉旧实例 -> 等端口释放 -> 拉起新实例
rem ===================================================================




:restart
echo.
if "%DSH_MISSING%"=="1" (
    echo [DSH] 找不到 dsh 命令。
    echo       请先执行:  npm install -g @deepseek-ai/dsh
    set "RC=1"
    goto :after
)

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" >nul 2>&1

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
    echo [DSH] !! 没能结束 PID !KILLFAIL!，多半是它当初以管理员权限启动的。
    echo        这种情况请用管理员身份跑一次 stop，之后就再也不用提权了。
    echo        或者去任务管理器手动结束该进程。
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
> "%VBS%" echo CreateObject("WScript.Shell").Run "cmd /c call " ^& Chr(34) ^& "%~f0" ^& Chr(34) ^& " __run__", 0, False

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
    powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 30 -Encoding UTF8 -EA SilentlyContinue"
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
    echo [DSH] !! 没能结束 PID !KILLFAIL!，多半是它当初以管理员权限启动的。
    echo        请用管理员身份跑一次本脚本的 stop，之后就再也不用提权了。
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
if not "!PORT_PID!"=="" (
    echo [DSH] 运行中 ^(PID !PORT_PID!^)
    echo [DSH] 地址 http://127.0.0.1:%PORT%
    set "RC=0"
) else (
    echo [DSH] 未运行。
    set "RC=1"
)
if exist "%AUTOVBS%" (
    echo [DSH] 登录自启: 已开启 ^(启动文件夹 %AUTOVBS^)
) else (
    echo [DSH] 登录自启: 未开启
)
if "%IS_ADMIN%"=="1" (
    echo [DSH] 当前权限 : 管理员 ^(本脚本不需要提权也能用^)
) else (
    echo [DSH] 当前权限 : 普通用户 ^(正常^)
)
if "!PORT_PID!"=="" goto :after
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
if "!PORT_PID!"=="" exit /b 1
set "LASTURL="
call :get_url
if not defined LASTURL exit /b 1
echo !LASTURL!
exit /b 0
rem ===================================================================
rem  取进程 PID —— 机器可读
rem  stdout 只有 PID 一行，退出码 0 = 在跑, 1 = 没跑
rem ===================================================================




:pid
call :port_pid
if "!PORT_PID!"=="" exit /b 1
echo !PORT_PID!
exit /b 0
rem ===================================================================
rem  等待服务就绪 —— 给脚本轮询用
rem  用法: dsh-panel.bat wait [秒数，默认 60]
rem  退出码 0 = 已就绪, 1 = 超时
rem ===================================================================




:wait
set "WAITMAX=%~2"
if not defined WAITMAX set "WAITMAX=60"
for /l %%i in (1,1,!WAITMAX!) do (
    call :port_pid
    if not "!PORT_PID!"=="" exit /b 0
    timeout /t 1 /nobreak >nul 2>&1 || ping -n 2 127.0.0.1 >nul 2>&1
)
exit /b 1
rem ===================================================================
rem  日志
rem ===================================================================




:log
if exist "%LOG%" (
    powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 60 -Encoding UTF8"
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
for /f "usebackq delims=" %%b in (`powershell -NoProfile -Command "(Get-Content '%PROFDIR%\package.json' -Raw -EA SilentlyContinue|ConvertFrom-Json).dsh.profile.bundles" 2^>nul`) do echo      %%b
echo.
echo  [额外插件 dependencies · 可用 remove 卸载]
for /f "usebackq delims=" %%p in (`powershell -NoProfile -Command "$d='%PROFDIR%'; $j=Get-Content (Join-Path $d 'package.json') -Raw -EA SilentlyContinue|ConvertFrom-Json; $j.dependencies.PSObject.Properties|ForEach-Object{ $p=[IO.Path]::Combine($d,'node_modules',$_.Name,'package.json'); $v='(未安装)'; if(Test-Path -LiteralPath $p){$v=(Get-Content -LiteralPath $p -Raw|ConvertFrom-Json).version}; '      '+$_.Name+'   '+[string]$v }" 2^>nul`) do echo %%p
echo.
echo  提示:
echo    - 想卸载:  "%SCRIPT%" remove ^<包名^>   （或选菜单 [15]）
echo    - 上面只列了 profile 自己的 manifest。官方配置树还会叠加两层：
echo      profile 里的 cordis.patch.yml，以及 \%DSH_HOME%\cordis.patch.yml
echo      这两层里的插件不在上面列出，要删得手工改这两个文件。
echo    - 内置的 @deepseek-ai/dsh-base / dsh-panel-app 属于框架本体，别删
echo.
echo  官方配置树 ^(dsh --profile %PROFILE% --dump-config^):
if not "%DSH_MISSING%"=="1" call "%DSH_CMD%" --profile %PROFILE% --dump-config
goto :after


rem ===================================================================
rem  资源占用 —— 看 dsh 进程本身吃多少
rem ===================================================================




:usage
call :port_pid
if "!PORT_PID!"=="" (
    echo [DSH] 服务没在跑，先启动。
    goto :after
)
echo.
echo  ---------------- 资源占用 ----------------
powershell -NoProfile -Command "$p=Get-Process -Id !PORT_PID! -EA SilentlyContinue; if($p){ '  PID          : ' + $p.Id; '  内存(工作集) : ' + [math]::Round($p.WorkingSet64/1MB,1) + ' MB'; '  内存(私有)   : ' + [math]::Round($p.PrivateMemorySize64/1MB,1) + ' MB'; '  累计 CPU    : ' + [math]::Round($p.CPU,1) + ' 秒'; '  线程数       : ' + $p.Threads.Count; '  句柄数       : ' + $p.HandleCount } else { '  进程不存在' }" 2>nul
echo  磁盘占用:
set "DSH_DATA_DIR=%DSH_HOME%"
powershell -NoProfile -Command "$r='%DSH_DATA_DIR%'; $a=(Get-ChildItem $r -Recurse -File -EA SilentlyContinue | Measure-Object Length -Sum); $s=(Get-ChildItem (Join-Path $r 'sessions') -Recurse -File -EA SilentlyContinue | Measure-Object Length -Sum); '    DSH_HOME 总计 : ' + [math]::Round($a.Sum/1MB,1) + ' MB  (' + $a.Count + ' 个文件)'; '    其中会话   : ' + [math]::Round($s.Sum/1MB,1) + ' MB'" 2>nul
echo  -----------------------------------------------
goto :after


rem ===================================================================
rem  登录自启 —— 走「启动文件夹」，纯用户级，不需要管理员
rem  （不用 schtasks，那个创建任务本身就要管理员权限）
rem ===================================================================




:autostart
if not exist "%STARTUP%" mkdir "%STARTUP%" >nul 2>&1
> "%AUTOVBS%" echo CreateObject("WScript.Shell").Run "cmd /c call " ^& Chr(34) ^& "%~f0" ^& Chr(34) ^& " start", 0, False
if exist "%AUTOVBS%" (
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
call :up_version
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
if defined NODEREQ echo       dsh 要求  : !NODEREQ!

rem ---------- 2/6 选渠道 ----------
echo [2/6] 查询可更新版本 ...
call :pick_channel
if "!PICKOK!"=="0" (
    set "RC=1"
    goto :after
)
echo.
echo       目标     : @deepseek-ai/dsh@!UPCH!
echo.

rem ---------- 3/6 备份（必须）----------
echo [3/6] 备份 ~/.dsh （会话日志格式会变，官方要求更新前先备份）...
call :up_backup
if "!UPBKOK!"=="0" (
    echo [DSH] !! 备份失败，为安全起见中止更新。
    echo       确认 %DSH_HOME% 存在且可写后再试。
    set "RC=1"
    goto :after
)

rem ---------- 4/6 停服 ----------
call :port_pid
set "WASRUNNING=0"
if not "!PORT_PID!"=="" (
    echo [4/6] 停止运行中的实例 ^(PID !PORT_PID!^) ...
    call :do_stop
    call :wait_port_free
    set "WASRUNNING=1"
) else (
    echo [4/6] 当前没有运行中的实例 ...
)

rem ---------- 5/6 安装 ----------
echo [5/6] 安装中，网络慢的话耐心等一下 ...
if "!PMGR!"=="pnpm" (
    call pnpm add -g @deepseek-ai/dsh@!UPCH!
) else (
    call npm install -g --engine-strict @deepseek-ai/dsh@!UPCH!
)
if errorlevel 1 (
    echo.
    echo [DSH] !! 安装失败。常见原因：网络/镜像源、权限、Node 版本不够。
    echo       备份还在： !UPBK!
    echo       换源重来： npm config set registry https://registry.npmjs.org
    set "RC=1"
    goto :up_restart
)

rem ---------- 清理（洁癖）----------
echo       清理 npm 缓存 ...
if "!PMGR!"=="pnpm" (
    call pnpm store prune
) else (
    call npm cache clean --force
)

rem ---------- 6/6 版本对比 ----------
rem     装完先重新定位一次 dsh —— 本进程启动时它可能还没装、或不在 PATH 上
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
if not "!OLDVER!"=="" if not "!NEWVER!"=="" if not "!OLDVER!"=="!NEWVER!" echo       -> 版本已变化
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
if "%DSH_MISSING%"=="1" exit /b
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
for /f "usebackq delims=" %%v in (`powershell -NoProfile -Command "(Get-Content -LiteralPath '%PKGJSON%' -Raw -EA SilentlyContinue | ConvertFrom-Json).version" 2^>nul`) do set "CURVER=%%v"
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
set "UPTS="
for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "UPTS=%%t"
if not defined UPTS set "UPTS=manual"
set "UPBK=%USERPROFILE%\.dsh-backup-!UPTS!"
mkdir "!UPBK!" >nul 2>&1
if not exist "!UPBK!" exit /b
for %%f in (settings.yaml .credentials.yaml .env) do (
    if exist "%DSH_HOME%\%%f" copy /y "%DSH_HOME%\%%f" "!UPBK!\" >nul 2>&1
)
rem robocopy: 退出码 0-7 都算成功，>=8 才是真失败
rem 备份的是 %DSH_HOME% 本体 —— DSH_HOME 改了也能备对，不会备错目录
robocopy "%DSH_HOME%" "!UPBK!\dsh" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XD cache >nul 2>&1
if errorlevel 8 exit /b
set "UPBKOK=1"
echo       备份完成: !UPBK!
exit /b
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
if "%DSH_MISSING%"=="1" (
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
echo [DSH] 安装中 ...
call "%DSH_CMD%" plugin --profile %PROFILE% add "!ADDPKG!"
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

rem --- 1. 备份 profile 配置（官方建议：package.json / lockfile / workspace / patch 一起备）---
call :rm_backup

rem --- 2. 官方建议卸载前先停掉 dsh，避免删到一半 ---
call :port_pid
set "WASRUNNING=0"
if not "!PORT_PID!"=="" (
    echo [DSH] 先停掉运行中的实例 ^(PID !PORT_PID!^) ...
    call :do_stop
    call :wait_port_free
    set "WASRUNNING=1"
)

rem --- 3. 卸载（转发给 profile 目录里的 pnpm remove）---
echo [DSH] 卸载中 ...
call :need_pnpm
if errorlevel 1 (
    set "RC=1"
    goto :after
)
call "%DSH_CMD%" plugin --profile %PROFILE% remove "!RMPKG!"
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
set "RMTS="
for /f "usebackq delims=" %%t in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul`) do set "RMTS=%%t"
if not defined RMTS set "RMTS=manual"
set "RMBK=%USERPROFILE%\.dsh-backup-plugins-!RMTS!"
mkdir "!RMBK!" >nul 2>&1
if not exist "!RMBK!" (
    echo [DSH] !! 备份目录建不出来，为安全起见中止。
    set "RC=1"
    exit /b
)
for %%f in (package.json pnpm-lock.yaml pnpm-workspace.yaml cordis.patch.yml) do (
    if exist "%PROFDIR%\%%f" copy /y "%PROFDIR%\%%f" "!RMBK!\" >nul 2>&1
)
echo [DSH] profile 配置已备份: !RMBK!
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
if not defined BKON (
    echo.
    echo [DSH] 没有勾选任何备份，未删除任何东西。
    goto :after
)
echo.
echo [DSH] 即将删除上面勾选的备份，删了就没了。
set "ANS="
set /p "ANS=     确认?（y/N）: "
if /i not "!ANS!"=="y" (
    echo [DSH] 已取消。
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
call :u_mark !T10! "10. 脚本临时文件    " "%TEMP%\dsh-panel-hidden.vbs"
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
rem    出参 : BKON —— 勾选了的备份路径（用 | 分隔），空 = 一个都没勾
rem    退出 : 回车结束勾选并返回调用方
rem ------------------------------------------------------------------


:u_bk_manage
set "BKTITLE=%~1"
if not defined BKTITLE set "BKTITLE=历史备份管理"
set "BKCNT=0"
set "BKON="
rem  只扫一次并缓存 —— 每次重画都重扫的话顺序会变，勾选就错位了
for /f "usebackq tokens=1,2,3 delims=#" %%a in (`powershell -NoProfile -Command "$l=@(); $l+=@(Get-ChildItem -LiteralPath '%DSH_HOME%\backup' -Directory -EA SilentlyContinue); $l+=@(Get-ChildItem -Path '%USERPROFILE%' -Directory -Filter '.dsh-backup*' -EA SilentlyContinue); $l+=@(Get-ChildItem -LiteralPath '%USERPROFILE%\.dsh-archive' -Directory -EA SilentlyContinue); foreach($d in $l){ $n=0; $z=0; foreach($f in (Get-ChildItem -LiteralPath $d.FullName -Recurse -File -EA SilentlyContinue)){ $n++; $z+=$f.Length }; '{0}#{1}#{2}' -f $d.FullName, [math]::Round($z/1MB,1), $n }" 2^>nul`) do (
    set /a BKCNT+=1
    set "BKN!BKCNT!=%%a"
    set "BKS!BKCNT!=%%b"
    set "BKC!BKCNT!=%%c"
)

:u_bk_manage_loop
if not defined DBG cls
echo.
echo  ==================== !BKTITLE! ====================
echo   勾选 = 删掉它，不勾 = 保留
echo   输入编号切换，a 全选删除，n 全保留，直接回车结束
echo.
if !BKCNT! EQU 0 echo     没有找到历史备份。
if !BKCNT! GTR 0 for /l %%i in (1,1,!BKCNT!) do call :u_bkmark %%i "!BKN%%i!" "!BKS%%i!" "!BKC%%i!"
set "UIN="
set /p "UIN=     请输入: "
if "!UIN!"=="" exit /b
if /i "!UIN!"=="a" call :u_bkall 1
if /i "!UIN!"=="n" call :u_bkall 0
if not "!UIN!"=="" call :u_bkhandle "!UIN!"
goto :u_bk_manage_loop


rem ------------------------------------------------------------------
rem  第 3 步：最终确认
rem ------------------------------------------------------------------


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
echo   备份会先落在 %DSH_HOME%\backup\，卸载时整体搬到 %USERPROFILE%\.dsh-archive\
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
if not "!PORT_PID!"=="" (
    echo      停止 PID !PORT_PID! ...
    call :do_stop
    call :wait_port_free
)
echo.
echo   2. 备份标记为「备份后删」的项
call :u_backup_marked
echo.
rem     顺序很关键：先删勾选的（按搬家前的真实路径删），再搬剩下的。
rem     反过来的话路径已经变了，删不到，等于没删。
echo   3. 删除勾选的历史备份
call :u_delete_backups
echo.
echo   4. 把剩下的备份搬到 archive，卸载完备份还在
call :u_archive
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
if not "!T9!"=="0" call :u_delpath "%AUTOVBS%"
if "!T1!"=="2" call :u_delpath "%AUTOVBS%"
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
for %%d in ("%~2") do set "UNM=%%~nxd"
set "UKEY=|%~2|"
set "UTMP="
if defined BKON set "UTMP=!BKON!"
set "UNEW=!UTMP:%UKEY%=!"
if "!UNEW!"=="!UTMP!" (
    echo     [ ] B%~1  !UNM!   %~3 MB   %~4 个文件
) else (
    echo     [X] B%~1  !UNM!   %~3 MB   %~4 个文件
)
exit /b


:u_bktoggle
set "UKEY=|%~1|"
set "UTMP="
if defined BKON set "UTMP=!BKON!"
set "UNEW=!UTMP:%UKEY%=!"
if "!UNEW!"=="!UTMP!" set "UNEW=!UTMP!!UKEY!"
set "BKON=!UNEW!"
exit /b


:u_bkall
if "%~1"=="1" (
    for %%n in (1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20) do (
        if !BKCNT! GTR %%n call :u_bktoggle "!BKN%%n!"
    )
) else (
    set "BKON="
)
exit /b


:u_bkhandle
for %%n in (1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20) do (
    if "%~1"=="%%n" (
        call :u_bktoggle "!BKN%%n!"
        exit /b
    )
)
exit /b


:u_bksummary
if not defined BKON (
    echo       无
    exit /b
)
set /a UJ=0
:u_bksummary_loop
set /a UJ+=1
if !UJ! GTR !BKCNT! exit /b
set "UTARGET=!BKN!!UJ!"
set "UKEY=|!UTARGET!|"
set "UTMP=!BKON!"
set "UNEW=!UTMP:%UKEY%=!"
if not "!UNEW!"=="!UTMP!" echo       - !UTARGET!
goto :u_bksummary_loop


rem ------------------------------------------------------------------
rem  子过程：确认页摘要
rem ------------------------------------------------------------------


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
call :u_path "%TEMP%\dsh-panel-hidden.vbs"
exit /b


:u_path
if "!UOP!"=="del" (
    call :u_delpath "%~1"
) else (
    call :u_bkpath "%~1"
)
exit /b


:u_delpath
if not exist "%~1" exit /b
if exist "%~1\" (
    rmdir /s /q "%~1"
) else (
    del /f /q "%~1"
)
exit /b


:u_bkpath
if not exist "%~1" exit /b
for %%d in ("%~1") do set "UNM=%%~nxd"
if not defined UNM exit /b
if exist "%~1\" (
    robocopy "%~1" "!UPBK!\!UNM!" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP >nul 2>&1
) else (
    if not exist "!UPBK!\!UNM!" mkdir "!UPBK!\!UNM!" >nul 2>&1
    copy /y "%~1" "!UPBK!\!UNM!\" >nul 2>&1
)
>> "!UPBK!\备份说明.txt" echo   %~1  ->  !UPBK!\!UNM!
exit /b


rem ------------------------------------------------------------------
rem  子过程：备份被标记为「备份后删」的项
rem ------------------------------------------------------------------


:u_backup_marked
set "ANYBK=0"
if "!T2!"=="1" set "ANYBK=1"
if "!T3!"=="1" set "ANYBK=1"
if "!T4!"=="1" set "ANYBK=1"
if "!T5!"=="1" set "ANYBK=1"
if "!T6!"=="1" set "ANYBK=1"
if "!T7!"=="1" set "ANYBK=1"
if "!T8!"=="1" set "ANYBK=1"
if "!T9!"=="1" set "ANYBK=1"
if "!T10!"=="1" set "ANYBK=1"
if "!ANYBK!"=="1" exit /b
echo      没有需要单独备份的项。
exit /b
call :bk_start
if not defined UPBK exit /b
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
exit /b


rem ------------------------------------------------------------------
rem  子过程：把 backup 目录搬到 archive（要活过卸载）
rem ------------------------------------------------------------------


:u_archive
if not exist "%DSH_HOME%\backup" exit /b
if not exist "%USERPROFILE%\.dsh-archive" mkdir "%USERPROFILE%\.dsh-archive" >nul 2>&1
robocopy "%DSH_HOME%\backup" "%USERPROFILE%\.dsh-archive" /E /MOVE /R:1 /W:1 /NFL /NDL /NJH /NJS /NP >nul 2>&1
echo      备份已搬到 %USERPROFILE%\.dsh-archive
exit /b


rem ------------------------------------------------------------------
rem  子过程：删除勾选的历史备份
rem ------------------------------------------------------------------


:u_delete_backups
if not defined BKON exit /b
set /a UIDX=0
:u_delete_backups_loop
set /a UIDX+=1
if !UIDX! GTR !BKCNT! exit /b
set "UTARGET=!BKN!!UIDX!"
set "UKEY=|!UTARGET!|"
set "UTMP=!BKON!"
set "UNEW=!UTMP:%UKEY%=!"
if not "!UNEW!"=="!UTMP!" (
    call :u_delpath "!UTARGET!"
    echo      已删除备份: !UTARGET!
)
goto :u_delete_backups_loop


rem ------------------------------------------------------------------
rem  子过程：卸载本体 / 清缓存
rem ------------------------------------------------------------------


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
if "%IS_ADMIN%"=="1" (
    echo  权限       : 管理员 ^(你其实不需要管理员也能用^)
) else (
    echo  权限       : 普通用户 ^(正常，脚本全程不需要提权^)
)
if "%DSH_MISSING%"=="1" (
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
if exist "%DSH_HOME%" (
    echo        存在
) else (
    echo        不存在 ^(启动一次 dsh 就会自动创建^)
)
echo      profile    : %PROFDIR%
if exist "%PROFDIR%" (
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
powershell -NoProfile -Command "$p='%SCRIPT%'; $b=[IO.File]::ReadAllBytes($p); try { $u=New-Object Text.UTF8Encoding($false,$true); $s=$u.GetString($b); if($s -match '[^\x00-\x7F]'){ $dst=Join-Path (Split-Path $p) ((Get-Item $p).BaseName + '-ansi.bat'); [IO.File]::WriteAllBytes($dst, [Text.Encoding]::GetEncoding(936).GetBytes($s)); '  !! 当前是 UTF-8 编码，中文会被截断成命令。' + [Environment]::NewLine + '     已自动生成 ANSI 副本: ' + $dst + [Environment]::NewLine + '     请改用那个副本，或用记事本把本文件另存为 ANSI。' } else { '  纯 ASCII / 已是 ANSI (正常)' } } catch { '  ANSI/GBK (正常)' }" 2>nul
rem --- Mark of the Web 检查 + 自动解封 ---
echo  MOTW 检查   :
powershell -NoProfile -Command "$z=Get-Item -LiteralPath '%SCRIPT%' -Stream Zone.Identifier -EA SilentlyContinue; if($z){ '  !! 文件带 Internet 标记，尝试自动解封 ...'; Unblock-File -LiteralPath '%SCRIPT%' -EA SilentlyContinue; if(Get-Item -LiteralPath '%SCRIPT%' -Stream Zone.Identifier -EA SilentlyContinue){ '  !! 解封失败，请右键文件选属性，勾选「解除锁定」' } else { '  已解封' } } else { '  无标记，正常' }" 2>nul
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




:get_tags
rem  一次性把 npm 上的全部 dist-tags 读出来。
rem  注意：latest 和 next 不一定不同 —— 官方随时可能把两者指向同一个版本，
rem  真正更新的预发布可能挂在 alpha 这类标签上，所以这里不写死任何标签。
rem
rem  用 npm dist-tag ls 而不是 npm view --json：
rem    前者是纯文本，一行一个「标签: 版本号」，解析简单、且不会被 npm 的
rem    任何额外输出（更新提示、警告）污染；后者是 JSON，输出里混进
rem    一点非 JSON 内容就整体解析失败，结果是静默返回空。
set "TAGS="
set "TAG_LATEST="
set "TAG_NEXT="
set "TAG_ALPHA="
for /f "usebackq tokens=1,2 delims=: " %%a in (`npm dist-tag ls @deepseek-ai/dsh 2^>nul`) do (
    if /i "%%a"=="latest" set "TAG_LATEST=%%b"
    if /i "%%a"=="next" set "TAG_NEXT=%%b"
    if /i "%%a"=="alpha" set "TAG_ALPHA=%%b"
)
if defined TAG_LATEST set "TAGS=1"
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
set "VERREL=unknown"
if "%~1"=="" exit /b
if "%~2"=="" exit /b
for /f "usebackq delims=" %%r in (`node -e "var f=function(v){var m=String(v).replace(/^v/,'').split('-'),a=m[0].split('.');return{a:[+a[0]||0,+a[1]||0,+a[2]||0],p:m.slice(1).join('-')}},x=f(process.argv[1]),y=f(process.argv[2]),c=(x.a[0]-y.a[0])||(x.a[1]-y.a[1])||(x.a[2]-y.a[2]);console.log(c>0?'older':(c<0?'newer':(x.p===y.p?'same':(x.p===''?'older':(y.p===''?'newer':'diff')))))" -- "%~1" "%~2" 2^>nul`) do set "VERREL=%%r"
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
if "!VERREL!"=="same"  set "VREL=   ^<-- 与当前相同"
if "!VERREL!"=="newer" set "VREL=   ^<-- 有新版本"
if "!VERREL!"=="older" set "VREL=   ^<-- 比当前旧"
if "!VERREL!"=="diff"  set "VREL=   ^<-- 同主版本，预发布不同"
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
call :get_tags
echo.
echo       可选渠道:
call :show_tag 1 "latest" "!TAG_LATEST!" "稳定线"
call :show_tag 2 "next"   "!TAG_NEXT!"   "预发布通道"
call :show_tag 3 "alpha"  "!TAG_ALPHA!"  "更新的预发布"
echo        [4] 手动输入具体版本号
echo.
if not defined TAGS (
    echo       !! 查不到 npm 上的版本信息，多半是网络不通。
    echo          不影响更新 —— 直接回车即可，npm 会自己去解析标签；
    echo          也可以选 [4] 手写版本号。
    echo          若 npm 需要代理才能访问 registry，记得设好 HTTP_PROXY /
    echo          HTTPS_PROXY，否则装的时候同样会失败。
    echo.
)
if not "!UPCH!"=="" goto :pick_channel_check
set /p "UPCH=     请输入序号（直接回车 = 1）: "
if "!UPCH!"=="" set "UPCH=1"
rem     查不到具体版本号时回退成「标签名」—— @latest / @next / @alpha 对 npm
rem     都是合法的安装目标，npm 自己会解析。这样网络查不到版本号也照样能更新。
if "!UPCH!"=="1" (
    if defined TAG_LATEST (set "UPCH=!TAG_LATEST!") else (set "UPCH=latest")
)
if "!UPCH!"=="2" (
    if defined TAG_NEXT (set "UPCH=!TAG_NEXT!") else (set "UPCH=next")
)
if "!UPCH!"=="3" (
    if defined TAG_ALPHA (set "UPCH=!TAG_ALPHA!") else (set "UPCH=alpha")
)
if not "!UPCH!"=="4" goto :pick_channel_check
set "UPCH="
set /p "UPCH=     请输入具体版本号（如 0.2.2-rc.5）: "

:pick_channel_check
if not "!UPCH!"=="" set "PICKOK=1"
if "!PICKOK!"=="0" echo       !! 没有拿到可用的版本号，中止。
exit /b
:do_stop
set "KILLFAIL="
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":%PORT% " ^| findstr "LISTENING"') do (
    taskkill /PID %%p /T /F >nul 2>&1
    if errorlevel 1 set "KILLFAIL=%%p"
)
exit /b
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
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":%PORT% " ^| findstr "LISTENING"') do set "PORT_PID=%%p"
exit /b


rem ===================================================================
rem  子过程：从日志里取带 token 的启动地址
rem    取到 -> LASTURL 有值；没取到 -> LASTURL 为空
rem ===================================================================




:get_url
rem  官方启动时打印的是 dsh web: 这一行，根 URL 带进程 token ——
rem  优先精确匹配它，匹配不到再退回扫含 token= 的 URL。
set "LASTURL="
for /f "usebackq delims=" %%u in (`powershell -NoProfile -Command "$c=Get-Content '%LOG%' -Raw -Encoding UTF8 -EA SilentlyContinue; if($c){ $m=[regex]::Matches($c,'dsh web:\s*(http://\S+)'); if($m.Count -gt 0){ $m[$m.Count-1].Groups[1].Value } else { $n=[regex]::Matches($c,'http://\S*token=\S*'); if($n.Count -gt 0){ $n[$n.Count-1].Value } } }"`) do set "LASTURL=%%u"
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
set "PICK=%PICK:~1%"
goto :norm_loop
rem ===================================================================
rem  收尾：菜单模式下回到菜单，命令行模式下按 RC 退出
rem ===================================================================




:after
if "%INMENU%"=="1" (
    echo.
    echo  -----------------------------------------------
    pause
    goto :menu
)
exit /b %RC%
