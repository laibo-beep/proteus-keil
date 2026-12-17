# Proteus Professional 原理图与 VSM 仿真

## 打开项目并规划连线

从正在运行的 `PDS.exe`、开始菜单快捷方式或已知安装位置定位 Proteus。Proteus 8 Professional 的启动程序通常位于安装目录的 `BIN\PDS.exe`。已有项目从 `File > Open Project` 打开 `.pdsprj`。新建项目从主页 `New Project` 进入向导，确认名称和保存目录，选择原理图模板，按任务选择 PCB 和固件模块。纯原理图或使用 Keil 编译产物时，在固件页选 `No Firmware Project`。工程有相对路径依赖时，工作副本保留 `.pdsprj` 与固件、模型、库等文件的相对布局。 [Labcenter 原理图教程](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Tutorial%20Basic/Tutorial/Introduction.htm)

根据目标电路核对器件的完整型号、VSM 模型和实际引脚，为多引脚电路列出“网络名 → 器件位号.引脚号”。连线前确认电源电压、公共地、复位与启动电平，以及需要外接的时钟、上拉或限流。隐藏供电脚由实际模型和 `Design > Configure Power Rails` 的映射决定，应纳入同一核对表。 [Labcenter 基础原理图录入](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Tutorial%20Basic/Tutorial/Basic_Schematic_Entry.htm)

## 放置与布线

1. 选中 `Schematic Capture` 标签和左侧 `Component Mode`。打开 `P`（`Pick Devices`），输入精确型号。必要时启用 `Show only parts with models?`。在结果中核对 `Device`、`Library`、描述与引脚预览，然后点 `OK` 将器件加入 `DEVICES`。例如通用电阻是 `DEVICE` 库的 `RES`，搜索词 `RES` 还会匹配大量其他器件。 [Labcenter 元件参考](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Capture%20Manual/OBJECT_SPECIFICS/Components.htm)
2. 在 `DEVICES` 选择器中点目标元件，在画布左键一次进入浮动放置，再移到目标网格点左键确认。需要旋转或镜像时，使用预览区的方向控制并核对已放置符号的引脚位置。双击元件主体打开属性，读取或设置位号、阻值、型号相关参数等。端子从左侧 `Terminals Mode` 选择 `GROUND`、`POWER` 或连接端子并放置，按网络表设置名称。 [Labcenter 基础原理图录入](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Tutorial%20Basic/Tutorial/Basic_Schematic_Entry.htm)
3. 放大到能区分引脚末端和器件外框。悬停在引脚末端，看到吸附提示后左键起线，移动到目标引脚末端或已确认的目标导线并左键完成。需要手动指定折点时，在中间网格点左键锚定线段。连入既有线段后核对分支结点。交叉线、电源端子、同名标签和总线端口均以实际网络成员为准。长线或密集引脚区域每次完成一小组并核对。 [Labcenter 布线参考](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Capture%20Manual/GENERAL_CONCEPTS/Wiring_Up.htm)
4. 每次打开对话框、滚轮缩放、移动视图或改变模块后重新截图，再定位下一批点击。确认浮动放置已结束，再切换到左侧黑箭头选择模式并双击元件查阅属性。用位号或状态栏反馈确认选中的对象。项目处于运行仿真时，先停止并等待恢复编辑状态，再修改电路或 `Program File`。

## 核对和保存

打开顶部模块工具栏的 `Design Explorer`，选择 `Netlist View`，在左树中展开图纸，点目标网络，在右侧查看组件引脚及真实引脚号。未命名导线会得到 `#00001` 一类的编号。复杂设计可执行 `Tool` 或 `Tools > Electrical Rules Check`，并检查报告里的预期悬空脚、输出冲突和缺少驱动的网络。保存 `.pdsprj`，需要交付核验时关闭再重开并核对关键网络。 [Labcenter 设计验证](https://www.labcenter.com/documentation/mergedProjects/Schematic%20Tutorial%20Basic/Tutorial/Design_Verification.htm)

本机 Proteus 8.10 SP3 已验证从空项目放置两只 `RES`，连通 `R1.2` 与 `R2.1`，在 `Design Explorer` 核对网络成员并保存、关闭、重开。流程可用于确认桌面输入、实际连线及文件持久化。

## 在 Proteus 内编写和构建固件

用新建项目向导的 `Create Firmware Project`，选择已安装且受支持的 Family、Controller、Compiler。已有原理图时，打开 MCU 的 `Edit Properties`，用 `Edit Firmware` 创建或进入配对的 VSM Studio 项目。已有固件项目可直接打开 `Source Code` 标签（Proteus 8.10 的名称）。添加源文件用 `Project > Add Files` 或 `Add New File`，双击项目树文件编辑 C、C++、汇编或其他由该工具链支持的源文件。保存源码，选择调试配置并运行 `Build > Build Project`（默认 `Ctrl+F7`），读取 `VSM Studio Output` 中的编译与链接结果，修正报错后重建。确认生成物已关联到原理图中的目标 MCU。 [Labcenter 固件开发](https://www.labcenter.com/documentation/mergedProjects/VSM%20Studio/Content/Firmware_Development.htm)

## 载入 Keil 固件并仿真

在 [Keil 工作流](keil.md) 完成目标构建后，停止仿真并双击原理图中的对应 MCU，在 `Edit Component` 的 `Program File` 选择已核验、与型号匹配的实际产物。常规仿真可使用 Intel HEX。源码调试可按模型使用 Cortex-M 的 ELF/DWARF（Keil 常见扩展名 `.axf`）或 Keil C51 的 OMF51。核对器件属性的 `Clock Frequency` 或模型对应时钟字段，按设计建立所需的电源、地、复位、启动和时钟。尽可能让固件与 `.pdsprj` 随工程一同移动，用重开对话框确认保存后的 `Program File` 仍能定位。 [Labcenter 外部编译器与调试格式](https://www.labcenter.com/compilers/)

用左下角 `Run` 开始仿真，通过 LED 电平、逻辑探针、示波器、虚拟终端或器件交互观察需求对应的输出。查看仿真消息和终端数据，记录可量化的结果（如电平、周期、串口文本）及尚未验证的用例。如果仿真启动失败，先读实际消息并检查模型支持、固件是否可读和引脚网络。 [Labcenter VSM 交互式仿真](https://www.labcenter.com/documentation/mergedProjects/VSM%20Simulation%20Manual/INTERACTIVE_SIMULATION/Basic_Skills.htm)
