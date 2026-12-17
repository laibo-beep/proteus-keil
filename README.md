# Proteus + Keil · Codex Skill

在 Windows 上用 Codex 操作 Proteus 原理图、构建 Keil µVision5 工程，并把编译出的固件加载到仿真电路中。适合需要同时排查电路接线、目标芯片和固件版本的单片机实验。

## 安装

准备 Windows 10 或 11、PowerShell 5.1 或 7 和支持本地技能的 Codex。按需自行安装 Proteus、Keil、编译器及器件包。仓库只提供技能和脚本。

在 PowerShell 中执行以下命令。若已有同名技能，请先保留自己的修改。

```powershell
$skills = Join-Path $HOME '.agents\skills'
New-Item -ItemType Directory -Force -Path $skills | Out-Null
git clone https://github.com/laibo-beep/proteus-keil.git (Join-Path $skills 'proteus-keil')
```

也可以下载仓库 ZIP，解压后把包含 `SKILL.md` 的文件夹改名为 `proteus-keil`，放入 `~/.agents/skills/`。重新打开 Codex 会话，输入 `$proteus-keil` 即可调用。

## 第一次使用

先试一个只读任务，确认能发现本机工具和工程目标。

> $proteus-keil 检查当前目录的 Keil 工程，列出每个 Target 的芯片、源文件和固件输出位置。先不要修改文件或下载到板子。

再尝试一次从构建到仿真的联调。

> $proteus-keil 在工程副本里让 LED 每 500 ms 翻转一次。先核对时钟和有效电平，重新构建固件，再用 Proteus 逻辑分析仪测量连续两次翻转的间隔。给出构建日志和实测结果。

## 单独运行脚本

在仓库根目录执行。请将示例工程路径替换为本机路径。

```powershell
& .\scripts\keil.ps1 Detect
& .\scripts\keil.ps1 Inspect -Project 'D:\Circuits\Blink\Blink.uvprojx'
& .\scripts\desktop.ps1 -Mode List
```

如果找不到 µVision，可通过 `-UvExe` 指定 `UV4.exe` 的完整路径。多目标工程在构建时需指定 `-Target`。

## 工作方式与限制

| 任务 | 参考 |
| --- | --- |
| 放置器件、检查网络、载入固件、运行仿真 | [Proteus 操作](references/proteus.md) |
| 检查目标、启用 HEX、构建和核对输出 | [Keil 操作](references/keil.md) |
| 识别窗口、截图、发送鼠标和键盘输入 | [Windows 桌面操作](references/desktop.md) |

桌面操作需要可交互的本地会话。脚本能截取目标窗口并发送输入，请先保存工作，确认窗口和进程 ID，操作期间避免切换焦点。截图和日志可能包含本机路径，分享前请检查。

构建成功只表明固件已生成。仿真需要可用的器件模型和正确的连线，实板下载还需要连接调试器。请分别记录构建、仿真和实板验证结果。

本项目为独立工具，与 Labcenter、Arm 或 OpenAI 没有隶属关系。
