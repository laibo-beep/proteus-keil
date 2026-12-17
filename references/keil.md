# Keil uVision5 固件工作流

## 定位 IDE 和构建目标

在 PowerShell 中调用本 Skill 的 `scripts/keil.ps1`。`Detect` 查找 PATH、已注册的安装位置、开始菜单快捷方式和常见目录，返回实际程序版本及同一安装目录中发现的编译器。uVision5 的可执行文件通常叫 `UV4.exe`。自定义安装可传 `-UvExe` 或设置 `KEIL_UVISION_EXE` 为该程序的绝对路径。编译器存在与否还要结合工程指定的版本、设备包及构建日志判断。 [Keil 命令行](https://www.keil.com/support/man/docs/uv4cl/uv4cl_commandline.htm)

```powershell
$keil = 'C:\path\to\proteus-keil\scripts\keil.ps1'
$project = 'D:\Circuits\Blink\Blink.uvprojx'
& $keil Detect
& $keil Inspect -Project $project
```

`Inspect` 读取 `.uvprojx` 或 `.uvproj` 的目标、具体器件、工具链、目标源文件及输出设置。多个目标必须在后续构建或启用 HEX 时指定 `-Target`。打开 IDE 可调用 `& $keil Open -Project $project -Target 'Flash Debug'`，用可见窗口的工程树与目标选择器确认打开结果。

根据器件确定编译器、设备支持和启动文件。Arm Cortex-M 工程检查工程选择的 Arm Compiler 版本、CMSIS、DFP、启动文件和链接配置。8051 工程检查 C51 安装、设备定义、启动与存储模型。Proteus 的器件型号、时钟和实际连线要和固件使用的寄存器、引脚复用和时序对应。

## 写代码和管理工程

1. 从工程的 `Groups` 和 `Sources` 找到实际参与目标构建的源文件，读取已有实现及调用约定。使用工作区编辑工具直接编写或修改 `.c`、`.h`、`.cpp` 或汇编文件，保留现有编码、工具链和生成代码的用户区约定。通过芯片资料或现有头文件核对 GPIO、时钟、外设地址、中断向量和有效电平。
2. 新文件需要加入正确的 Keil 目标。在 IDE 中选择目标，在对应分组使用 `Add Existing Files to Group`，或使用现有工程流程更新 `.uvprojx` 分组中的文件记录。核对 `FileName`、`FileType`、`FilePath`、设备包和相应编译选项。关闭使用同一个工程的 IDE 窗口后再从磁盘编辑工程 XML，避免关闭 IDE 时覆盖修改。用 `Inspect` 检查目标文件列表，再从构建日志确认新编译单元有参与。 [Keil 添加源文件](https://www.keil.com/support/man/docs/uv4cl/uv4cl_ca_sourcefiles.htm)
3. 新项目可复用兼容的设备工程模板，或用 `NewProject` 创建。在实际项目目录生成源文件、对应器件的启动代码及必要配置。`-Device` 建立基础目标，随后添加源文件与运行时组件。`-ImportXml` 可一步导入源文件分组、包含路径、宏和输出设置，XML 以当前安装的 `UV4\project_import.xsd` 为准。GUI 等价入口是 `Project → New µVision Project`，接着选择设备并按需配置 `Manage Run-Time Environment`。

```powershell
& $keil NewProject -Project $project -Device STM32F401RE -Target 'Flash Debug'
# 新路径的另一个项目可用 XML 导入已有源文件和配置
& $keil NewProject -Project 'D:\Circuits\Imported\Blink.uvprojx' `
  -ImportXml 'D:\Circuits\Imported\sources.xml' -Target 'Flash Debug'
```

在设备包已提供并确认合适的启动文件时，Arm 工程的导入 XML 可采用这样的结构。文件路径相对 `.uvprojx` 所在目录，`FileType` 和其他可选字段按已安装的 schema 选择。

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Project>
  <ToolsetName>ARM</ToolsetName>
  <Device>STM32F401RE</Device>
  <Output name="blink" path=".\Objects\" />
  <Groups>
    <Group>
      <GroupName>Application</GroupName>
      <Files>
        <File><FileName>main.c</FileName><FileType>1</FileType><FilePath>.\main.c</FilePath></File>
        <File><FileName>startup_stm32f401xx.s</FileName><FileType>2</FileType><FilePath>.\startup_stm32f401xx.s</FilePath></File>
      </Files>
    </Group>
  </Groups>
</Project>
```

该例中 `main.c` 还需提供启动文件所需的 `SystemInit()`，或引入设备包中的匹配系统初始化文件。按目标配置 CMSIS、头文件路径、链接与时钟。具体设备名以本机的 Keil 器件数据库为准。

### 直接使用 Keil 编辑器

用户要求在 uVision 窗口内编写时，用 `Open` 打开项目，再按 [Windows 桌面操作](desktop.md) 定位 `UV4` 窗口。确认目标选择器和 `Project` 工程树，展开对应分组，双击源文件。核对编辑器标签、源码和光标，再用 `keys` 与 `text` 操作选区、输入补丁并用 `Ctrl+S` 保存。每批编辑后重新取图，并从磁盘读取目标文件确认内容、缩进、编码和修改位置。长源码通常直接编辑文件即可，再切回 IDE 重载。若有未保存的编辑，先核对缓冲区内容再修改同一文件。

## 编译并确认固件

需要 `.hex` 时，在 `Project → Options for Target → Output` 勾选 `Create HEX File`，或用 `EnableHex` 修改指定目标。`Build` 执行增量编译，`Rebuild` 重新编译并链接目标。同一工程的 IDE 和命令行构建应顺序执行，避免同时写相同的输出目录。默认日志是独立的临时文件，可用 `-LogPath` 指定一个尚未存在的日志完整路径。 [Keil 生成 HEX](https://www.keil.com/support/man/docs/uv4cl/uv4cl_ca_createhexfile.htm)

```powershell
& $keil EnableHex -Project $project -Target 'Flash Debug'
& $keil Rebuild -Project $project -Target 'Flash Debug' `
  -ExpectedFirmware 'Objects\blink.hex' -TimeoutSeconds 180
```

- 查看 JSON 中的 `BuildSucceeded`、`KeilExitCode` 和 `Log`，阅读原始日志处理诊断。Keil 返回码 `0` 表示无错误和警告，`1` 表示仅警告，`2` 或 `3` 表示构建失败。助手脚本成功退出为 `0`，执行或项目配置异常为 `1`，构建失败或缺少有效日志为 `2`，找不到要求的固件或重新构建未刷新要求的固件为 `3`。
- `-ExpectedFirmware` 可指定绝对路径或相对工程目录的路径。省略时脚本枚举所选目标输出目录及输出名对应的常见固件。后处理输出到其他路径时显式传入该路径。交付新固件时使用 `Rebuild`，并检查 `ExpectedFirmwareVerified` 或清单中目标固件的 `Updated`。
- 安装中缺少指定编译器、器件包或授权时，用 IDE 的设备数据库、Pack Installer、目标选项及构建日志定位缺项。保存代码修改与诊断，取得所需组件后重新构建。

手动调用官方命令时，使工作目录指向项目所在目录，等 `UV4.exe` 退出后再读取日志和固件。引号紧跟 `-t`、`-o` 和 `-i` 与较早的 uVision5 兼容，脚本内部已处理。此机已测试的 uVision 5.11.1 对 `-sg` 参数会异常退出，脚本使用 `-j0` 做无界面构建。

## 在 Proteus 中加载并验证

1. 停止仿真，编辑原理图上的目标 MCU 器件，把新生成的受支持固件赋给 `Program File` 或该模型的 `Program` 属性，设置与项目一致的 MCU 时钟。优先让文件留在工程目录结构中。对于交付项目，保存并重新打开后核对固件路径。
2. 运行行为验证时，可按模型支持使用 `.hex`。需要源码断点时，在 Keil 启用调试信息，并按 Proteus 的处理器模型选择调试格式。常见 Cortex-M 模型支持含 ELF/DWARF 的 `.axf` 或 `.elf`，8051 Keil 工程可用 OMF51，最终以实际模型支持格式为准。 [Labcenter 处理器调试文件格式](https://www.labcenter.com/documentation/mergedProjects/VSM%20Simulation%20Manual/MICROPROCESSORS/Source_Level_Debugging.htm)
3. 启动仿真，检查实际波形、串口数据或引脚电平。把 Keil 的构建结果和 Proteus 观察到的结果各自记录，标明目标名称、固件路径和已验证的现象。
