<div align="center">

# dsh-panel.bat

**DeepSeek Harness (dsh) 的 Windows 管理面板 —— 零窗口、开机自启、可视化管控的后台常驻服务**

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4?logo=windows)](https://learn.microsoft.com/windows)
[![Shell: Batch](https://img.shields.io/badge/script-Batch-informational.svg)](dsh-panel.bat)

[快速开始](#快速开始) · [菜单](#菜单) · [命令行](#命令行模式) · [编码要求](#️-重要文件编码) · [文档](#文档)

</div>

---

## 这是什么

[DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（`dsh`）是 DeepSeek 开源的 agent harness。
官方推荐 `npx @deepseek-ai/dsh web` —— 但它会**开一个前台 cmd 窗口**，窗口一关服务就没了，
更没有开机自启、状态查看、日志、插件管理这些日常要用的东西。

`dsh-panel.bat` 就是把这些事一次做掉：

| 你想干的事 | 这个脚本怎么解决 |
|---|---|
| 后台跑着，别老开着窗口 | 用 `wscript` + 运行时生成的 VBS 以 `SW_HIDE` 拉起，**桌面 / 任务栏一个 cmd 窗口都不出现** |
| 开机就自动跑 | 往「启动文件夹」丢一个 VBS，**纯用户级，不需要管理员** |
| 想知道它在不在跑 | 菜单 `[07] 查看状态` —— 按端口精确定位 PID，不会误杀别的 node 进程 |
| 想看它干了啥 | 菜单 `[08] 查看日志` —— 最后 60 行 |
| 插件装了什么 | 菜单 `[09] 查看插件` —— 同时给出官方 `--dump-config` 配置树 |
| 吃多少资源 | 菜单 `[10] 查看资源占用` —— 内存 / CPU / 磁盘 |
| 升级别出事 | 菜单 `[13] 更新 dsh` —— **先备份再升**，并打印回滚命令 |
| 后悔了想清干净 | 菜单 `[16] 卸载 / 清理` —— 逐项三态，删前必确认 |

**设计取向**：使用者是**电脑小白**。

- 所有路径**自动探测**，不需要你填任何东西
- 所有危险操作（更新 / 删插件 / 卸载）都**先备份、后确认**
- 全程**不需要管理员权限**
- 文件统一从 `DSH_HOME` 推，改过 `DSH_HOME` 也不会备错目录

## 快速开始

### 第 1 步：装运行环境

Node.js、pnpm、dsh 一次补齐（已装的自动跳过）：

```cmd
dsh-panel.bat install
```

首次安装默认走 `latest`（稳定线）。想装更新的预发布版，在菜单里选 `alpha`。

### 第 2 步：启动

```cmd
dsh-panel.bat start
```

**不会弹出任何 cmd 窗口。** 脚本会等到服务真正就绪才返回。

### 第 3 步：打开 Web UI

```cmd
dsh-panel.bat url
```

输出带一次性 token 的地址，粘到浏览器即可。

> dsh 0.1.2+ 有浏览器鉴权：首次打开一次会换成签名 cookie，
> **之后 30 天内**直接访问 `http://127.0.0.1:3080` 也能进。

### 开机自启（可选）

```cmd
dsh-panel.bat autostart
```

### 全部功能都在一个交互式菜单里

```cmd
dsh-panel.bat
```

## 菜单

七段 17 项，按「用户动机的自然顺序」排：

```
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
    [13] 更新 dsh      先备份再升；选渠道时显示各版本号
    [14] 安装插件      按包名装（依赖 pnpm）
    [15] 删除插件      按包名卸载（先备份 profile 配置）

卸  [16] 卸载 / 清理   卸载本体 / 清数据 / 删备份

诊  [17] 环境体检      权限 / dsh 路径 / pnpm / MOTW / 端口

    [0] 退出
```

## 命令行模式

给自动化 / 快捷方式用。**在别的 .bat 里调用本脚本必须加 `call`**，否则控制权不返回。

| 命令 | 作用 |
|---|---|
| `dsh-panel.bat install [渠道]` | 补齐运行环境（渠道 = latest / alpha / 具体版本号） |
| `dsh-panel.bat backup` | 备份 DSH_HOME |
| `dsh-panel.bat start` | 启动（阻塞到就绪） |
| `dsh-panel.bat restart` | 重启 |
| `dsh-panel.bat stop` | 停止 |
| `dsh-panel.bat url` | 只输出启动地址（机器可读） |
| `dsh-panel.bat pid` | 只输出进程 PID（机器可读） |
| `dsh-panel.bat wait [秒]` | 等待服务就绪，默认 60 秒 |
| `dsh-panel.bat status` | 状态（退出码 0=在跑 1=没跑） |
| `dsh-panel.bat log` | 日志最后 60 行 |
| `dsh-panel.bat plugins` | 列出已安装插件 |
| `dsh-panel.bat usage` | 查看资源占用 |
| `dsh-panel.bat autostart` | 开启登录自启 |
| `dsh-panel.bat noautostart` | 取消登录自启 |
| `dsh-panel.bat update [渠道]` | 更新 dsh（先备份；交互时列出 latest / next / alpha 的具体版本号，并标出与当前版本的关系；**查不到版本号时回退成标签名仍可更新**；**失败会诊断原因并问你要不要自动修**） |
| `dsh-panel.bat pluginadd <包名>` | 安装插件 |
| `dsh-panel.bat remove <包名>` | 卸载插件 |
| `dsh-panel.bat uninstall` | 卸载本体 / 清理数据 / 删备份（入口里可只选「管理备份」）|
| `dsh-panel.bat doctor` | 环境体检（含编码自检、路径体检） |
| `dsh-panel.bat selftest` | 脚本自检 |
| `dsh-panel.bat debug` | 诊断模式，逐条回显（排查闪退用） |

退出码：**0 = 目标状态达成，1 = 失败**。

## ⚠️ 重要：文件编码与行尾

**`dsh-panel.bat` 必须是 ANSI/GBK（代码页 936）+ CRLF 行尾。**

GitHub 网页上中文显示成乱码是**正常的** —— 仓库里存的就是 GBK 原始字节，下载下来是好的。

如果你下载后双击报 `'xxx' 不是内部或外部命令`，说明中间某一步把它转成了 UTF-8：

- 用记事本「另存为 → 编码 → **ANSI**」重新存一次，或
- 运行 `dsh-panel.bat doctor`，脚本会**自动生成一份 ANSI 副本** `dsh-panel-ansi.bat`，改用那个即可

> 这是 cmd 的老毛病：用 GBK 解 UTF-8 会把多字节截断，碎片被当成命令执行。

### 行尾也必须是 CRLF

cmd 解析**纯 LF 行尾**的批处理文件时，多行括号块（`if ( ... )`）和 `goto :label`
都可能出错 —— 表现就是「菜单里选某一项，窗口直接闪掉」。

本仓库已经用 `.gitattributes` 做了强制：

```
*.bat text eol=crlf
```

所以 `git clone` 下来一定是 CRLF，**不用自己改**。
但如果你是在 Windows 上**新建**或**用编辑器另存**这个文件，
一定要确认两件事：

| 项 | 必须是 |
|---|---|
| 编码 | ANSI / GBK（代码页 936） |
| 行尾 | CRLF |

VS Code 用户：右下角把编码设成 **GBK (Code Page 936)**、行尾设成 **CRLF**，
并在 `settings.json` 里加上：

```json
"files.associations": { "*.bat": "bat" },
"files.eol": "\r\n"
```

## 兼容性

| 项 | 要求 |
|---|---|
| 系统 | Windows 10 / 11 |
| Node.js | **以 npm 上发布包的 `engines` 字段为准**，脚本现查现显示；安装时加 `--engine-strict` 由 npm 判定，不达标直接拒绝安装 |
| pnpm | dsh 插件通道的硬依赖，脚本可自动装（`npm i -g pnpm`） |
| 权限 | **全程不需要管理员** |

## 目录结构

```
.
├── dsh-panel.bat               # 主脚本（GBK 编码 + CRLF）
├── docs/
│   ├── usage.md       # 完整使用手册
│   └── scripting-guide.md  # 在别的脚本里调用它的规范
├── LICENSE
├── README.md
└── README.en.md
```

## 数据都放在哪

| 东西 | 位置 |
|---|---|
| dsh 的全部数据 | `%DSH_HOME%`，默认 `%USERPROFILE%\.dsh` |
| 脚本的日志 | `%DSH_HOME%\logs\dsh-panel.log` |
| 备份 | `%USERPROFILE%\.dsh-backup\<时间戳>\`；卸载时搬到 `%USERPROFILE%\.dsh-archive\` |
| 登录自启 | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\DSH-Panel.vbs` |

`DSH_HOME` 可以用环境变量改，脚本里**所有**跟 dsh 数据有关的路径都会跟着走。

## 安全说明

- 脚本会**删除本机文件**（`[16] 卸载 / 清理`），所以：删前一定备份、一定二次确认、并且**逐项列出来让你勾**
- 明确**不会碰**：`~/.agents`（跟别的 agent 工具共享）、Node.js / npm / pnpm 本体
- **不会**自动跑 `pnpm store prune`（会清掉整个 store，可能影响你别的项目）
- **默认关闭遥测**（官方默认是 `FEEDBACK_ONLY`，只在提交反馈时上传；脚本常驻后台静默运行，所以直接关掉）
- 卸载时**不会**替你删 `dsh-panel.bat` 自己 —— 删了就没法再装回来

## 已知问题

| 现象 | 处理 |
|---|---|
| 选某个菜单项后窗口直接关掉 | 用 `cmd /k dsh-panel.bat debug` 跑。`debug` 会打开 `echo on` 逐条回显，**最后停在哪条就是出错点**；`cmd /k` 保证窗口不关 |
| 端口 3080 被占 | 改脚本里 `set "PORT=3080"`。dsh 官方也支持 `--port 0` 让系统挑空闲端口 |
| 菜单里输入编号没反应 | 脚本内部的括号块里不能用半角括号，所有提示语都已改成全角 |

## 文档

- [完整使用手册](docs/usage.md)
- [脚本调用指南](docs/scripting-guide.md)
- [DeepSeek Harness 官方文档](https://deepseek-ai.github.io/deepseek-harness/)

## 致谢

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) —— 本脚本的宿主，MIT 许可
- [Node.js](https://nodejs.org/) / [pnpm](https://pnpm.io/) / [npm](https://www.npmjs.com/)

## 免责声明

本项目是**第三方工具**，与 DeepSeek 官方无任何关联。

dsh 处于开发者预览阶段，官方明确说明「未来将出现破坏兼容性的变更」。
请先读一遍脚本再决定运行它 —— 尤其是 `[16] 卸载 / 清理`。

## 许可

[Apache License 2.0](LICENSE) © 2026 azerl7

本项目采用 **Apache-2.0**。

选它而不是 GPL/AGPL，对使用者来说差别很实际：

| | Apache-2.0 | AGPL-3.0 |
|---|---|---|
| 能不能塞进闭源商业产品 | ✅ **可以** | ❌ 必须同样开源 |
| 专利授权 | ✅ **§3 明确授权专利** | ❌ 没有 |
| 网络使用条款 | ❌ 没有 | ✅ §13 有传染性 |
| 分发时必须带 | LICENSE 原文、NOTICE、版权声明、标注修改 | 同上，且传染性更强 |

**对本项目的实际约束**：

- 分发时要带上 `LICENSE`（仓库已有）、`NOTICE`（仓库已有）和版权声明
- 改了代码要**标注修改**（写清楚改了啥即可）
- **没有任何传染性** —— 你可以把它放进闭源产品里分发

dsh 本体是 DeepSeek 的项目，采用 **MIT** 许可，两者互不冲突 ——
本脚本只是以独立进程调用 dsh，没有链接或修改它的代码。