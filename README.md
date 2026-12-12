# RM27 PowerControl V0.1

基于 **STM32G474CBT6** 的超级电容功率控制板固件。项目通过双 ADC 同步采样测量供电侧和电容侧的电压、电流，通过 CAN 接收裁判系统功率限制与缓冲能量，并反馈底盘功率、电容能量和控制状态。

> [!IMPORTANT]
> **当前版本用于采样和 CAN 联调，主功率 PWM 已锁定。** HRTIM 计数器继续运行以触发采样，TA1、TA2、TB1、TB2 保持关闭。CAN 使能请求、按键清错和自动恢复都不能解除编译期锁定。新板还没有实测标定数据，反馈功率和能量仅供联调。

[快速开始](#快速开始) · [硬件接口](#硬件接口) · [运行流程](#运行流程) · [CAN 协议](#can-协议) · [采样与保护](#采样与保护) · [调试与排查](#调试与排查) · [工程维护](#工程维护)

## 项目范围

本工程从原功率控制板固件迁移到 LQFP48 封装，保留双向 Buck-Boost 控制和超级电容管理，移除了无线充电接收、ASK/FSK 通信、HRTIM Timer E 及其 DMA。

| 功能 | 当前状态 |
| --- | --- |
| 主回路采样 | ADC1、ADC2 同步采集 IA、IR、VA、IB、VB，经 DMA 搬运并滤波 |
| 辅助采样 | ADC4 读取温度原始码和辅助电源分压，尚未实现摄氏度换算及过温保护 |
| 通信 | FDCAN3 使用 Classic CAN，支持两种反馈 ID、充电限制和通信超时处理 |
| 功率控制 | 已迁移四种变换模式、功率调节、峰值电流模式控制和电容容量估算。锁定期间不执行带载闭环 |
| 故障处理 | 已接入五路模拟看门狗、HRTIM 故障中断、短路检测、欠压处理和蜂鸣提示。硬件关断效果待实测 |
| 人机接口 | 按键和蜂鸣器已接入。保留 WS2812 驱动，默认关闭刷新 |

## 快速开始

仓库包含构建所需的 HAL、CMSIS、启动文件和生成代码。普通编译无需先运行 CubeMX。

### 工具准备

| 工具 | 用途 | 本项目验证环境 |
| --- | --- | --- |
| CMake 和 Ninja | 配置与构建 | CMake 3.31.6、Ninja 1.13.2。工程要求 CMake 3.22 或以上 |
| Arm GNU Toolchain | 编译、链接与检查固件 | `arm-none-eabi-gcc` 13.3.0，需同时提供 `g++`、`objcopy` 和 `nm` 等交叉工具 |
| Python 3 | 检查 ELF 和 BIN | 使用标准库 |
| 主机版 g++ | 在电脑上运行数据测试 | 支持 C++14 |
| STM32CubeMX | 修改引脚、时钟或外设时使用 | 工程记录为 6.14.1，STM32Cube FW_G4 V1.6.3 |

### VS Code 终端命令

在 VS Code 中打开项目根目录，选择 PowerShell 终端。直接运行 [ega.ps1](ega.ps1)，无需配置快捷键或安装 VS Code 扩展。

```powershell
.\ega -help                # 查看全部命令的中文说明
.\ega commit-push -help    # 只查看指定命令的说明，不执行操作
.\ega check-env            # 检查工具链、预设和 Git 配置，不联网
.\ega build                # 增量构建 Debug
.\ega rebuild              # 清理并重新构建 Debug
.\ega rebuild Release      # 清理并重新构建 Release
.\ega test                 # 构建 Debug，检查锁定固件并运行主机测试
.\ega package              # 构建并测试 Release，生成本地 ZIP 包
```

打包结果位于 `build/packages/`，包含 ELF、HEX、BIN、MAP 和 SHA-256 清单。文件名包含构建预设、Git 短提交号和时间戳。工作区有未提交的改动时会附加 `dirty`。打包不会上传文件。

#### 分支切换和同步

```powershell
.\ega status             # 检查本地改动
.\ega fetch              # 更新 origin 的远端分支信息和标签
.\ega branches           # 列出本地和远端分支，星号标记当前分支
.\ega switch main        # 切换到已有分支
.\ega pull               # 从当前分支的上游快进更新
```

如果远端有 `origin/feature/can`，本地还没有该分支，先执行 `.\ega fetch`，再执行 `.\ega switch feature/can`。Git 能唯一匹配时会创建跟踪分支。用 `.\ega previous` 切回上一个分支。

`pull` 只允许快进。若本地和远端各有独立提交，先用 `.\ega log` 和 `.\ega branches` 核对历史与上游，再决定是否合并或变基。刚创建且未设置上游的分支，可在首次发布时使用 `.\ega push`。

#### 新建分支、提交和推送

从当前提交新建并切换到本地分支。首次推送时会在 `origin` 创建同名分支并设置上游。

```powershell
.\ega new-branch feature/can
.\ega status
.\ega commit "调整 CAN 反馈逻辑" -File USER/Src/Communication.cpp
.\ega push
```

`-File` 提交指定文件在磁盘上的全部改动，包括未暂存的部分。其他文件即使已经暂存，也会留在暂存区。路径相对项目根目录，含空格时请加引号。若要只提交某几行，先用 `git add -p` 暂存，再执行不带 `-File` 和 `-All` 的 `.\ega commit "提交说明"`。

也可以一次完成构建、测试、提交和推送。以下两种范围任选其一。

```powershell
.\ega commit-push "更新项目说明" -File README.md
.\ega commit-push "更新采样逻辑和说明" -All
```

默认只提交已暂存的内容。**`-All` 会把整个项目中未被忽略的新增、修改和删除一起纳入提交**，请先核对 `.\ega status`。组合命令默认测试 Debug 工作区，可追加 `-Preset Release`。若只暂存部分文件，测试仍使用磁盘上的工作区内容。构建或测试失败会停止后续操作。推送失败时本地提交会保留，处理连接或认证问题后执行 `.\ega push` 即可重试。

#### 常用 Git 命令速查

表中每个命令都在 PowerShell 中以 `.\ega` 开头。输入 `.\ega -help` 查看分组说明，或输入 `.\ega merge -help` 查看单个命令用法。

| 操作 | 命令示例 |
| --- | --- |
| 查看远端、重命名当前分支、删除本地分支 | `remotes`、`rename-branch feature/adc`、`delete-branch feature/old` |
| 暂存、取消暂存 | `add README.md`、`unstage README.md`。用 `-All` 代替路径可处理全部文件 |
| 对比工作区、暂存区 | `diff`、`staged`，均可追加文件路径 |
| 查历史和行来源 | `log`、`show HEAD`、`blame USER/Src/UserTask.cpp`、`reflog` |
| 临时收起改动 | `stash "切换分支前"` 默认仅收起已跟踪文件，追加 `-All` 包含未跟踪文件 |
| 查找和恢复临时改动 | `stash-list`、`stash-show 0`、`stash-apply 0`。用 `stash-pop 0` 恢复成功后删除记录 |
| 合并或变基 | `merge feature/can`、`rebase origin/main`。变基会改写本地提交历史 |
| 应用或撤销某次提交 | `cherry-pick 提交号`、`revert 提交号`。后者创建反向提交 |
| 查看、创建、推送标签 | `tags`、`tag v0.1.0`、`push-tag v0.1.0` |

发生冲突时，先执行 `.\ega status` 查看冲突文件。手动解决后用 `.\ega add 文件路径` 暂存，再运行对应的 `merge-continue`、`rebase-continue`、`cherry-pick-continue` 或 `revert-continue`。需要中止时将后缀换成 `-abort`。

### 获取与手动构建

以下命令在 Windows PowerShell 中执行。已有本地工程时，直接从项目根目录运行 CMake 命令。

```powershell
git clone https://github.com/DuanMou-0603/RM27_PowerControl_V0.1.git
cd RM27_PowerControl_V0.1

cmake --preset Debug
cmake --build --preset Debug --parallel

cmake --preset Release
cmake --build --preset Release --parallel
```

构建产物位于 `build/Debug/` 或 `build/Release/`，文件名前缀为 `RM27_PowerControl_V0.1`。调试器使用 `.elf` 查看符号和变量，`.hex` 和 `.bin` 是固件镜像，`.map` 可用于核对中断和 RAM 函数地址。构建目录不纳入版本控制。

### 验证构建

```powershell
python USER/Tests/verify_locked.py build/Debug/RM27_PowerControl_V0.1.elf
python USER/Tests/verify_locked.py build/Release/RM27_PowerControl_V0.1.elf

g++ -std=c++14 -O2 -IUSER/Inc USER/Tests/DataTest.cpp -o build/DataTest.exe
./build/DataTest.exe
$LASTEXITCODE
```

- [固件检查](USER/Tests/verify_locked.py) 应打印 `PASS`。脚本核对应用入口、四个中断向量、主中断的 RAM 复制范围，并检查锁定版中没有链接 `HAL_HRTIM_WaveformOutputStart`。
- [主机测试](USER/Tests/DataTest.cpp) 成功时无输出，退出码为 `0`。覆盖双 ADC 解包、占位样本丢弃、看门狗窗口、CAN 字段布局和功率编码。

上述测试可离线完成。实际 ADC 精度、总线通信、PWM 波形及故障关断仍需在目标板上验证。

## 硬件接口

目标器件为 STM32G474CBT6，LQFP48 封装。[工程配置](RM27_PowerControl_V0.1.ioc) 使用 25 MHz 外部晶振、170 MHz 系统时钟和 2.9 V 内部参考。ADC 转换时钟为 42.5 MHz。实际晶振和参考电压需与板卡核对。

| 信号 | MCU 引脚 | 外设与用途 |
| --- | --- | --- |
| IA、IR | PA2、PA3 | ADC1 IN3、IN4，A 侧电流和裁判系统供电电流 |
| IB | PB11 | ADC2 IN14，电容侧电流 |
| VA | PA1 → PB1 | OPAMP3 跟随输出，ADC1 IN12 采样 |
| VB | PB0 → PA6 | OPAMP2 跟随输出，ADC2 IN3 采样 |
| 参考缓冲 | PB13 → PB12 | OPAMP4 输入和输出，PB13 由板上 VREF+ 网络提供参考 |
| 温度、辅助电源 | PB15、PB14 | ADC4 IN5、IN4，顺序对应 DMA 下标 0、1 |
| IA、IB 快速比较 | PA0、PA7 | COMP3、COMP2 正输入，比较器输出分别可在 PB7、PB9 观察 |
| DAC 锯齿波 | PA4、PA5 | DAC1 CH1、CH2，同时连接内部比较器 |
| A、B 两组功率输出 | PA8、PA9、PA10、PA11 | HRTIM1 TA1、TA2、TB1、TB2，当前锁定 |
| CAN | PB3、PB4 | FDCAN3 RX、TX，接板载 CAN 收发器 |
| 按键、蜂鸣器、LED | PC13、PA12、PB10 | 上拉输入、TIM1 CH2N、TIM2 CH3 |
| 下载与调试 | PA13、PA14 | SWDIO、SWCLK |

PB1 和 PA6 在 CubeMX 中显示为 Shared Analog，对应运放外部输出与 ADC 共用引脚。IA、IB 的 ADC 采样支路和快速比较支路使用不同的引脚。

## 运行流程

上电后，[main.c](Core/Src/main.c) 初始化时钟和外设，随后调用 [systemStart()](USER/Src/UserTask.cpp)。应用关闭四路功率输出，读取芯片 UID，配置看门狗，启动模拟外设、DMA、CAN 和定时器。启动等待约 400 ms 后进入常规调度，主循环通过 `__WFI()` 等待中断。

```mermaid
flowchart TD
    H[HRTIM Master Compare1] --> A[ADC1 / ADC2 同步扫描]
    A --> D[DMA1 Channel1 循环缓冲区]
    D --> M[MREP 中断检查并解包]
    M --> S[电压、电流、功率与电容状态]
    S --> T[TIM6 周期任务]
    T --> F[CAN 状态反馈]
    C[CAN 控制指令] --> L[功率目标与充电限制]
    L --> P{功率输出已获授权且已开启?}
    S --> P
    P -->|当前版本| X[保持功率输出关闭]
    P -->|带载分支| B[闭环调节与 DAC 更新]
    A --> W[模拟看门狗]
    W --> E[HRTIM Fault 与错误记录]
```

| 事件 | 标称频率 | 执行内容 |
| --- | ---: | --- |
| HRTIM Master 周期 | 250 kHz | 由 170 MHz × 32 ÷ 21760 得到，每周期触发一次双 ADC 扫描 |
| HRTIM Master 重复中断 | 62.5 kHz | 每 4 个周期检查一次 DMA，更新测量值和变换模式。输出开启后才执行电流调节与容量估算的数据收集 |
| TIM6 更新 | 4 kHz | 检查功率启停条件，轮询四组低频任务 |
| 每组低频任务 | 1 kHz | 更新毫秒计数、按键、蜂鸣器、低电压状态和 ADC4 等 |
| CAN 反馈 | 500 Hz | 每 8 个 TIM6 周期尝试发送一帧，同时检查接收超时 |

### 功率控制逻辑

[PowerManager.cpp](USER/Src/PowerManager.cpp) 根据 VB 与 VA 的比值，在 `BUCK`、`BUCKBOOST`、`BOOSTBUCK`、`BOOST` 之间切换。相邻模式采用不同的进入和退出阈值，减少边界处的反复切换。

控制器以裁判系统功率限制为基础，结合缓冲能量相对 57 J 的偏差修正目标功率。带载分支将目标功率换算为电流目标，再根据电容电压、充放电电流及电感电流限制调整 DAC 锯齿波。比较器事件送入 HRTIM。当前锁定固件可观察采样和模式变量，无法据此验证闭环性能。

## CAN 协议

FDCAN3 配置为 **Classic CAN、1 Mbit/s、11 位标准 ID、8 字节数据帧**。下文以控制板为收发视角，字节下标从 0 开始，多字节整数使用小端序。字段定义见 [CanFrames.hpp](USER/Inc/CanFrames.hpp)，收发逻辑见 [Communication.cpp](USER/Src/Communication.cpp)。

### 接收控制帧 `0x061`

| 字节 | 字段 | 含义 |
| --- | --- | --- |
| 0 | 控制位 | 见下表 |
| 1～2 | `refereePowerLimit` | 无符号 16 位，单位 W |
| 3～4 | `refereeEnergyBuffer` | 无符号 16 位，单位 J |
| 5 | `activeChargingLimitRatio` | 0～255，主动充电限制开启时使用 |
| 6～7 | 保留 | 发送时填 0 |

| 字节 0 | 置 1 时的行为 |
| --- | --- |
| bit 0 | 请求允许 DC-DC 输出，仍受板卡授权和故障状态限制 |
| bit 1 | 请求系统复位，正常联调保持 0 |
| bit 2～4 | 保留，填 0 |
| bit 5 | 请求清除允许恢复的错误 |
| bit 6 | 启用主动充电限制。目标电压按 `28.8 × √(比例 / 255)` 计算，范围限制在 10～28.8 V |
| bit 7 | 选择反馈 ID `0x052`，置 0 时使用 `0x051` |

**联调示例** 发送标准帧 `0x061`，数据为 `80 50 00 39 00 00 00 00`。这帧保持 DC-DC 使能请求关闭，指定功率上限 80 W、缓冲能量 57 J，并选择 `0x052` 反馈。将首字节改为 `00` 可切回 `0x051`。

收到有效指令后，若超过 500 ms 未再收到指令，软件清除连接标记，功率目标回退至 5 W，并恢复默认充电电压目标。超时处理不会解除输出锁，也不会自动切回默认反馈 ID。

### 发送反馈帧 `0x051` / `0x052`

当前两种反馈使用相同的 8 字节布局。

| 字节 | 字段 | 解码方式 |
| --- | --- | --- |
| 0 | `statusCode` | 见状态位表 |
| 1～2 | `chassisPower` | 底盘功率，单位 W，按 `(原始值 - 16384) / 64` 解码 |
| 3～4 | `refereePower` | 裁判系统供电功率，解码方式同上 |
| 5～6 | `chassisPowerLimit` | 底盘可用功率上限，单位 W。锁定时不叠加电容额外功率 |
| 7 | `capEnergy` | 以滤波后的电容电压平方估算，28.8 V 对应 250，编码上限 255 |

| 状态位 | 含义 |
| --- | --- |
| bit 7 | 实际输出使能状态，当前应为 0 |
| bit 6 | 反馈格式选择，1 对应 `0x052` |
| bit 5～4 | 固定为二进制 `01`，无线充电关闭 |
| bit 3～2 | 0 为裁判功率限制，1 为电容最高电压限制，2 为主动充电目标限制，3 合并充放电电流限制 |
| bit 1～0 | 0 为正常或警告，1 为自动恢复类，2 为手动恢复类，3 为不可恢复类 |

功率解码应先将原始值扩展到有符号整数或浮点数再减偏置。例如字节 `00 40` 对应 0 W，`C0 3F` 对应 −1 W。状态字节只保留错误等级的低两位，排查警告需查看 `errorData.errorCode`。

## 采样与保护

### 双 ADC 数据布局

DMA 循环缓冲区 `adcData.rawData12` 包含 16 个 32 位字。每次触发产生 4 个字，连续 4 次触发构成一个处理块。[Sampling.hpp](USER/Inc/Sampling.hpp) 只累加下表中的有效样本。

| 组内偏移 | 低 16 位 · ADC1 | 高 16 位 · ADC2 |
| --- | --- | --- |
| 0 | IN3 · IA | IN14 · IB |
| 1 | IN4 · IR | IN3 · VB，丢弃 |
| 2 | IN12 · VA | IN3 · VB |
| 3 | IN12 · VA，丢弃 | IN3 · VB，丢弃 |

标定输入是每路 **四次采样之和**，满量程为 16380。IR 在换算后额外取反。代码使用 `iChassis = iR - iA`、`pReferee = vA × iR` 和 `pChassis = vA × iChassis`。移除无线充电后，电容电流直接取 IB。

### 模拟看门狗

以下数值来自 [Config.hpp](USER/Inc/Config.hpp)，用于描述当前软件配置。新板尚未验证这些阈值、传感器方向和故障响应，不能据此确定硬件额定能力。

| 监测量 | ADC 看门狗 | HRTIM 路径 | 暂用参数 |
| --- | --- | --- | ---: |
| VA | ADC1 AWD1 | EEV1 → Fault1 | 29.0 V |
| IA | ADC1 AWD2 | EEV2 → Fault2 | ±20.0 A |
| IR | ADC1 AWD3 | EEV3 → Fault3 | ±6.5 A |
| VB | ADC2 AWD1 | EEV4 → Fault4 | 30.5 V |
| IB | ADC2 AWD2 | EEV5 → Fault5 | ±25.5 A |

CubeMX 生成的 0～4095 是初始化占位范围。启动时 `Protection::configAWDG()` 按标定系数反算单次转换阈值，写入 ADC1 的 TR1、TR2、TR3 和 ADC2 的 TR1、TR2。AWD2、AWD3 使用高 8 位编码。当前 [Calibration.hpp](USER/Inc/Calibration.hpp) 借用旧板 512 的系数，三个目标 UID 字均为 0，`boardCalibrated` 为 `false`。

## 调试与排查

第一次联调以确认采样、通信和锁定状态为目标。当前仓库没有新板的实测记录。

| 现象或目标 | 建议检查 |
| --- | --- |
| 确认程序已进入调度 | `sysData.systemInited` 应为 true，`sysData.vTick` 持续递增 |
| 确认功率输出锁定 | `sysData.outputAuthorized`、`psData.outputABEnabled` 均应为 false。HRTIM 计数器运行符合预期 |
| 查看新芯片身份 | `sysData.hardwareUID[0..2]` 保存实读 UID。当前 `sysData.uidMatches` 应为 false |
| 采样不更新 | 观察 `adcData.sampleBlocks` 和 `missingBlocks`，检查 ADC1 连续 DMA 请求、DMA1 Channel1 和 MREP 中断 |
| 电流或电压通道错位 | 对照上面的 DMA 表，检查 `adcData.tempData[0..4]`。顺序为 IA、IR、VA、IB、VB，字段名中的 temp 指临时数据 |
| 查看温度与辅助电压 | `adcData.temperatureRaw` 是原始码，`adcData.vAux` 是 PB14 引脚电压 |
| CAN 无反馈 | 核对波特率、标准帧、DLC 和反馈 ID。检查 `rxData1`、`ctrlData.refLoop.isConnected` 及 TIM6 回调 |
| 持续蜂鸣或故障 | 查看 `errorData.errorLevel`、`errorData.errorCode` 和对应 ADC 阈值。错误位定义在 [Config.hpp](USER/Inc/Config.hpp) |

## 工程维护

| 路径 | 维护内容 |
| --- | --- |
| [USER/Src](USER/Src) | 应用启动、任务调度、功率管理、通信、按键、蜂鸣器与 PID |
| [USER/Inc](USER/Inc) | 配置、标定、采样解包、协议和共享数据结构 |
| [USER/Tests](USER/Tests) | 主机数据测试与锁定版固件检查 |
| [Core](Core) | CubeMX 外设初始化、HAL 配置、中断入口及 `main.c` |
| [Drivers](Drivers) | STM32G4 HAL 和 CMSIS 依赖 |
| [CMakeLists.txt](CMakeLists.txt) · [cmake](cmake) | 应用源文件、交叉编译工具链与固件镜像生成 |
| [链接脚本](STM32G474XX_FLASH.ld) · [启动汇编](startup_stm32g474xx.s) | Flash / RAM 布局、向量表、RAM 执行段复制 |

### 重新生成 CubeMX 代码后

1. 检查 `main.c` 的 `USER CODE BEGIN 2` 仍调用 `systemStart()`，DMA 时钟初始化早于 ADC 和 TIM。
2. 检查 TIM、HRTIM、FDCAN 的 HAL 回调宏均为 `1U`，Master 使用重复中断 `MREP`。
3. 保留 USER 中的 HRTIM Master、HRTIM Fault、FDCAN3 IT0 处理函数，避免在 `stm32g4xx_it.c` 重复定义。
4. 检查链接脚本中的 `.code_in_ram` 与 `.data` 仍能由启动代码连续复制，重新运行 Debug、Release 构建和锁定版检查。

进一步阅读可从 [USER 应用说明](USER/README.md)、[CBT6 CubeMX 配置指南](STM32G474CBT6_CubeMX_Guide.md) 和 [CubeMX 迁移修改清单](CubeMX_修改清单.md) 开始。后两份文档保留了迁移前的配置差异，当前行为以仓库中的源码和构建结果为准。
