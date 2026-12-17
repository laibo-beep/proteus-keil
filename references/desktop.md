# Windows 桌面操作

[桌面脚本](../scripts/desktop.ps1) 在交互式 Windows 10/11 会话中运行，支持 Windows PowerShell 5.1 和 PowerShell 7，无需额外 PowerShell 模块。Proteus 和 Keil 各自使用预先安装的版本。脚本在应用前台窗口取图，按原图的物理像素发送输入。目标应用若以更高权限运行，Windows 可能阻止自动输入。 [Microsoft SendInput 文档](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput)

## 识别窗口和执行动作

把 `$desktop` 指向本 Skill 中 `scripts/desktop.ps1` 的完整路径。命令示例中的文件位于系统临时目录。

```powershell
& $desktop -Mode List
# 从实际列表选择 PDS 或 UV4 的进程 ID
$appPid = 12345
$png = Join-Path $env:TEMP ('proteus-keil-' + [guid]::NewGuid() + '.png')
& $desktop -Mode Capture -ProcessId $appPid -OutputPath $png
```

应用刚启动时，等其出现在 `List` 中再取图。用可用的图像查看工具打开返回的 PNG。坐标原点是这张 PNG 的左上角，按原图宽高计算像素。用缩放预览或局部裁剪测量时，换算回原图位置。确认窗口标题、工程名称、画布、弹窗及当前操作模式。

按观察结果写入 JSON 动作数组。以下像素仅用于演示格式。每次都从新的截图读取实际坐标。

```json
[
  {"type":"click","x":180,"y":90},
  {"type":"wait","ms":250},
  {"type":"keys","keys":["Ctrl","A"]},
  {"type":"text","text":"STM32F401RE"}
]
```

```powershell
# $actionFile 指向写入上述数组的 JSON 文件
& $desktop -Mode Run -ProcessId $appPid -SnapshotPath "$png.json" -ActionsPath $actionFile
```

| 动作 | 参数 |
| --- | --- |
| `click`、`doubleClick` | `x`、`y`，可选 `button` 为 `left`、`right` 或 `middle` |
| `move` | `x`、`y` |
| `drag` | `x`、`y`、`toX`、`toY`，可选 `button` |
| `scroll` | `x`、`y`、`delta`，`120` 通常表示向上一格 |
| `keys` | 同时按下的虚拟键名列表，如 `["F7"]` 或 `["Ctrl","Shift","S"]` |
| `text` | `text` 字符串，换行和制表符会分别发送 Enter 和 Tab |
| `wait` | `ms`，范围为 0 到 10000 |

## 检查动作效果

- Capture 保存窗口图像和同名 `.png.json`。Run 会核对原窗口进程、句柄、标题、范围与 DPI。若切到新弹窗，先停在引发弹窗的动作，重新 Capture 后继续。菜单、模式或图面内容也可能原地变化，应主动取图确认。
- 每批动作都核对界面结果。遇到部分完成时按错误中的完成项数复核当前状态，再从剩余步骤继续。按键或点击被接收，仅代表输入已发送。
- 先在正确的输入框用短文本确认结果。Proteus 8.10 的项目路径输入框可能在快速输入长路径时丢字。使用 `Browse` 选择，或保留原有剪贴板内容后用 `Ctrl+V` 粘贴，并核对对话框显示的完整路径。长源码优先作为真实源文件编辑再交给 IDE，避免编辑器自动缩进、输入法或快捷键改变文本。
- 旧版应用、Windows 焦点策略或桌面锁定可能影响取图和输入。切回目标窗口，重新 Capture 并核对 DPI 或坐标。应用不可用时继续完成源码和可独立验证的构建工作，报告待完成的界面操作。 [Microsoft 窗口激活文档](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setforegroundwindow)
