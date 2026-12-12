# STM32G474CBT6 去无线充电版 CubeMX 配置指南

版本：2026-12-08。目标：STM32G474CBT6 / LQFP48，移除无线充电接收功能，保留超级电容、双向 Buck-Boost、PCM 电流控制、CAN、辅助采样、蜂鸣器和原 LED 接口。

## 1. 本文依据与使用方式

已实际读取的配置文件：

```text
E:\RM\Hardware\Cap and WPT\wpt\PowerControlBoard_Software_FieldVersion\RM2025-PowerControlBoard.ioc
```

原文件记录 CubeMX 6.13.0、STM32Cube FW_G4 V1.6.1、STM32G474RBT6 / LQFP64；SHA256 为 `27BED500AFF84D220A7F5FA0361FF92F0A2874F1E7846FF4D879EE066D132931`。

同时核对了 `Core/Src/adc.c`、`hrtim.c`、`dac.c`、`comp.c`、`opamp.c`、`tim.c`、`fdcan.c`、`stm32g4xx_hal_msp.c`、`PowerManager.cpp`、`UserTask.cpp` 和 `Core/Inc/PowerManager.hpp`。原目录 `E:\RM\wpt\...` 当前不可访问，本文使用上面的实际工程副本。

下面的数值是针对这份工程的配置，不是 CubeMX 默认值。标记“目标调整”的条目需要在新工程中修改；其余为保留原功能的设置。本文仅为配置与迁移文档，没有修改原 `.ioc` 或完成新固件移植，也没有在 CubeMX GUI 中执行生成验证。

建议先完成第 2～16 节，生成到独立目录，再按第 17 节接入原应用代码。最后使用第 18 节核验。

## 2. 新建 CBT6 工程并导入原配置

1. 打开 STM32CubeMX，选择 **New Project / MCU Selector**。
2. 搜索完整型号 `STM32G474CBT6`，确认封装为 **LQFP48**，创建工程。
3. 使用 **File > Import Project**，选择原 `RM2025-PowerControlBoard.ioc`；先预览导入结果，再应用到新的 CBT6 工程。不同版本按钮可能显示为 `Try Import`、`Import` 或 `OK`。
4. 将新工程保存到独立目录，例如 `CBT6_NoWPT`，工程名使用 `PowerControlBoard_CBT6_NoWPT`。
5. 导入后逐项执行下文。原 PC0～PC9 的若干功能在 LQFP48 上没有对应引脚，导入不可能自动完成所有调整。
6. 如果所用版本不支持这一步导入，就保留原 `.ioc` 在另一个窗口对照，在新 CBT6 工程中按本文手工配置。

不要只在文本编辑器里把型号从 RBT6 改成 CBT6，也不要在原工程目录直接点击 Generate Code。导入流程见 [ST CubeMX 官方说明](https://dev.st.com/stm32cube-docs/stm32cubemx/6.18.0/en/docs/markup/CubeMX_UserManual/chapters/11_11_tutorial_1_from_pinout_to_project_c_code_generation_using_an_mcu_of_the_stm32f4_series.html)。

## 3. 先删除无线充电专用资源

在 **Pinout & Configuration** 中取消以下项目。导入后的残留警告也需要清理。

| 原资源 | 新工程处理 | 原因 |
|---|---|---|
| OPAMP1，PA3 输入、PA2 输出 | Disable | 原 C 路无线充电电压采样；释放 PA2/PA3 |
| COMP6，PB11 输入、PC6 输出 | Disable | FSK 接收；释放 PB11 |
| TIM5 CH1，PB2 | Disable | 原 COMP6_OUT 到 TIM5 的 FSK 输入捕获 |
| HRTIM Timer E、TE1/TE2 | Disable | 原无线充电接收功率级 |
| HRTIM1_E DMA / DMA1_Channel2 | 删除请求 | 不再更新 E 路占空比 |
| TIM8 CH1/CH2 测试输出 | Disable | 删除 ASK 通信测试初始化及通道配置 |
| PA15 COMM1、PC7 COMM2 | 删除通信配置 | PA15 可改为未使用模拟输入模式 |
| PC1 / ADC2_IN7 | 删除旧通道 | 原无线充电电流采样 |
| PC2、PC3、PC4 的原采样分配 | 解除后按第 6 节重分配 | 信号保留，换 GPIO 和 ADC 通道 |

原 `.ioc` 没有 TIM8 条目，但实际 `tim.c` 和 `main.c` 已加入过 TIM8 测试代码，因此仅清理 `.ioc` 不够，生成后的应用代码也要检查。

OPAMP4 是剩余 INA240 的参考电压缓冲，必须保留。COMP2/COMP3 是主 PCM 控制比较器，也必须保留。

## 4. 配置 SYS、RCC 与 170 MHz 时钟

### 4.1 SYS

路径：**System Core > SYS**。

| 设置 | 目标值 |
|---|---|
| Debug | Serial Wire |
| Timebase Source | SysTick |
| VREFBUF Mode | Internal voltage reference / Internal mode |
| Internal voltage reference scale | SCALE2，约 2.9 V |
| VREFBUF high impedance | Disable |
| UCPD Dead Battery Signals | Disable |

生成代码应包含以下等效调用：

```c
HAL_SYSCFG_VREFBUF_VoltageScalingConfig(SYSCFG_VREFBUF_VOLTAGE_SCALE2);
HAL_SYSCFG_EnableVREFBUF();
HAL_SYSCFG_VREFBUF_HighImpedanceConfig(SYSCFG_VREFBUF_HIGH_IMPEDANCE_DISABLE);
```

VREF+ 是 20 脚。它通过外部连线接 PB13，PB12 则是缓冲输出，连接各 INA240 的参考输入；不要把 PB12 直接短接到 VREF+。该模式与 SCALE2 的含义可参见 [ST VREFBUF 应用说明](https://www.st.com/resource/en/application_note/an5690-how-to-use-vrefbuf-peripheral-on-stm32-mcus-and-mpus-stmicroelectronics.pdf)。

### 4.2 RCC 和 Clock Configuration

路径：**System Core > RCC**，HSE 选择 **Crystal/Ceramic Resonator**；然后进入 **Clock Configuration**。

| 设置 | 原工程及目标值 |
|---|---|
| HSE 输入频率 | 25 MHz，前提是新板仍装 25 MHz 晶振 |
| PLL Source | HSE |
| PLLM | /5 |
| PLLN | x68 |
| PLLR | /2，SYSCLK 来源 |
| PLLP / PLLQ | /2；需要对应输出时开启 |
| PLL VCO input / output | 5 MHz / 340 MHz |
| SYSCLK / HCLK | 170 MHz / 170 MHz |
| AHB / APB1 / APB2 分频 | /1 / /1 / /1 |
| FDCAN kernel clock | PCLK1，170 MHz |
| ADC12 / ADC345 kernel clock | SYSCLK，170 MHz |
| HRTIM 时钟 | 保留原时钟路径，显示 170 MHz |
| Power regulator | 对应 170 MHz 的 Range 1 Boost |

ADC 的实际转换时钟还要在 ADC 参数里设为同步 /4，即 42.5 MHz，不是直接使用 170 MHz 转换。若晶振频率改变，先重算 PLL 与外设时钟，不能直接照抄本表。

## 5. 按最新原理图分配 GPIO

在 Pinout 图上选定以下功能。遇到 PA6/PB1 的共享模拟功能，允许 OPAMP 输出与对应 ADC 输入同时使用；这不是 GPIO 冲突。

| 脚号 | GPIO | 外设功能 | 建议信号名 |
|---:|---|---|---|
| 8 | PA0 | COMP3_INP | IA_PCM |
| 9 | PA1 | OPAMP3_VINP | VA_DIV |
| 10 | PA2 | ADC1_IN3，Single-ended | IA |
| 11 | PA3 | ADC1_IN4，Single-ended | IR |
| 12 | PA4 | DAC1_OUT1，外部及内部连接 | DAC1_OUT1 |
| 13 | PA5 | DAC1_OUT2，外部及内部连接 | DAC1_OUT2 |
| 14 | PA6 | OPAMP2_VOUT + ADC2_IN3 | VB |
| 15 | PA7 | COMP2_INP | IB_PCM |
| 16 | PB0 | OPAMP2_VINP | VB_DIV |
| 17 | PB1 | OPAMP3_VOUT + ADC1_IN12 | VA |
| 22 | PB10 | TIM2_CH3，AF1 | LED |
| 25 | PB11 | ADC2_IN14，Single-ended | IB |
| 26 | PB12 | OPAMP4_VOUT | VREF |
| 27 | PB13 | OPAMP4_VINP | VREFBUF |
| 28 | PB14 | ADC4_IN4 | AUX |
| 29 | PB15 | ADC4_IN5 | TEMPERATURE |
| 30 | PA8 | HRTIM1_CHA1，AF13 | HRTIM1_CHA1 |
| 31 | PA9 | HRTIM1_CHA2，AF13 | HRTIM1_CHA2 |
| 32 | PA10 | HRTIM1_CHB1，AF13 | HRTIM1_CHB1 |
| 33 | PA11 | HRTIM1_CHB2，AF13 | HRTIM1_CHB2 |
| 34 | PA12 | TIM1_CH2N，AF6 | BUZZER |
| 37 | PA13 | SYS_SWDIO | SWDIO |
| 38 | PA14 | SYS_SWCLK | SWCLK |
| 40 | PB3 | FDCAN3_RX，AF11 | CAN3_RX |
| 41 | PB4 | FDCAN3_TX，AF11 | CAN3_TX |
| 44 | PB7 | COMP3_OUT，AF8 | COMP3_OUT |
| 46 | PB9 | COMP2_OUT，AF8 | COMP2_OUT |
| 2 | PC13 | GPIO Input、Pull-up | BTN |
| 5 / 6 | PF0 / PF1 | HSE OSC_IN / OSC_OUT | OSC_IN / OSC_OUT |

所有 ADC、OPAMP、COMP 模拟输入以及 DAC 引脚设为 Analog、No pull。PA8～PA11 为 AF push-pull、No pull、Very High speed。PB3/PB4、PB7/PB9、PB10、PA12 可沿用原工程 Low speed。

PB8/BOOT0 保留硬件下拉；其启动作用还取决于芯片选项字节，不能仅靠 CubeMX 的 GPIO 模式决定。PA15、PB2、PB5、PB6 未使用时可设 Analog、No pull；PC14/PC15 未使用 LSE 时同样处理。

电源：1 脚 VBAT 无备用电池时接 3.3 V；24/36/48 脚 VDD 接 3.3 V；21 脚 VDDA 接 3.3VA；19 脚 VSSA、23/35/47 脚 VSS 接对应地。保留去耦和 VREFBUF 所需电容。完整封装资料见 [ST G474 数据手册](https://www.st.com/resource/en/datasheet/stm32g474cb.pdf)。

### 原 ADC12_IN6～IN9 去向

| 原网络 | 原脚 | 目标 |
|---|---|---|
| ADC12_IN6 | PC0 | 已核对的旧网表只有 MCU 网络标签，没有采样前端，本文不启用；如新板增加此信号，可另用 PB2/ADC2_IN12，但要增加相应扫描与软件处理 |
| ADC12_IN7 | PC1 | 原无线充电电流，删除 |
| ADC12_IN8 | PC2 | IR，改 PA3/ADC1_IN4 |
| ADC12_IN9 | PC3 | IA，改 PA2/ADC1_IN3 |

IA/IB 各有 ADC 采样支路和 COMP 快速控制支路。搬移 ADC 支路时保留各自原 RC 网络，不要把两条支路简单短在一起。

## 6. 配置 ADC1、ADC2 双 ADC 同步采样

路径：**Analog > ADC1 / ADC2**。先启用 PA2、PA3、PB1 对应 ADC1 输入，以及 PB11、PA6 对应 ADC2 输入，再设置扫描序列。

### 6.1 公共参数

| 参数 | ADC1 | ADC2 |
|---|---|---|
| Resolution / Data Alignment | 12 bits / Right | 同左 |
| Clock Prescaler | Synchronous PCLK /4 | 同左 |
| Scan Conversion Mode | Enable | Enable |
| Number of Conversions | 4 | 4 |
| Continuous / Discontinuous | Disable / Disable | Disable / Disable |
| Low Power Auto Wait / Oversampling | Disable / Disable | Disable / Disable |
| End Of Conversion | Single conversion | Single conversion |
| Overrun | Data overwritten | Data overwritten |
| DMA Continuous Requests | Enable | Disable，由 ADC1 搬运双 ADC 数据 |
| External Trigger | HRTIM TRG1，Rising edge | 从机，跟随 ADC1，不单独开软件连续转换 |
| Gain Compensation / Offset | 0 / None | 同左 |

在 ADC1 的 Multi-mode 参数中选择：

1. **Dual regular simultaneous mode**，对应 `ADC_DUALMODE_REGSIMULT`。
2. DMA access 选择支持 12/10-bit 分辨率的打包模式，对应 `ADC_DMAACCESSMODE_12_10_BITS`；ADC 本身仍是 12-bit。
3. Two Sampling Delay 保留 1 cycle。
4. ADC1 为 Master，ADC2 为 Slave；ADC2 不添加独立 DMA 请求。

### 6.2 原扫描序列与新扫描序列

| Rank | 原 ADC1 | 原 ADC2 | 新 ADC1 | 新 ADC2 |
|---:|---|---|---|---|
| 1 | IN9，IA | IN5，IB | IN3，PA2，IA | IN14，PB11，IB |
| 2 | IN8，IR | IN3，VB，占位 | IN4，PA3，IR | IN3，PA6，VB，占位 |
| 3 | IN12，VA | IN3，VB | IN12，PB1，VA | IN3，PA6，VB |
| 4 | IN3，VWPT | IN7，IWPT | IN12，重复 VA，占位 | IN3，重复 VB，占位 |

每个 Rank 都设为 Single-ended、12.5 cycles、无偏移。

这里保留 4 个 Rank，是为了沿用现有 `rawData12[4 * HRTIM_INT_SCALER]` 的布局和每次触发的转换长度。Rank 2 的 ADC2、Rank 4 的两路是占位样本，不应作为额外独立信号使用。若改为三 Rank，需要一起修改 DMA 长度、累加步长、数据解包和采样时序，本指南不采用该方案。

现有代码从每个打包字低 16 位读取 ADC1、高 16 位读取 ADC2。新布局为：

```text
word 0: low16 = IA, high16 = IB
word 1: low16 = IR, high16 = VB duplicate (discard)
word 2: low16 = VA, high16 = VB
word 3: low16 = VA duplicate, high16 = VB duplicate (discard)
```

因此关闭所有 WPT 条件编译后，前三个字的主控制解包位置可以保持不变。不要只改 GPIO，却让 ADC1 Rank1 仍为 IN9，或让 ADC2 Rank1 仍为 IN5。

## 7. 配置 ADC 模拟看门狗与保护链路

路径：**ADC1 / ADC2 > Parameter Settings > Analog Watchdog**。看门狗监测的是物理 ADC 通道，不是扫描 Rank。

| ADC / 看门狗 | 新监测通道 | 信号 | 原通道 | 后续 HRTIM 路径 |
|---|---|---|---|---|
| ADC1 AWD1 | IN12 | VA | IN12，不变 | EEV1 -> Fault1，OVP_A |
| ADC1 AWD2 | IN3 | IA | IN9 -> IN3 | EEV2 -> Fault2，OCP_A |
| ADC1 AWD3 | IN4 | IR | IN8 -> IN4 | EEV3 -> Fault3，OCP_R |
| ADC2 AWD1 | IN3 | VB | IN3，不变 | EEV4 -> Fault4，OVP_B |
| ADC2 AWD2 | IN14 | IB | IN5 -> IN14 | EEV5 -> Fault5，OCP_B |

1. 启用以上五个看门狗，ADC2 AWD3 关闭。
2. AWD1 使用 Single regular channel；AWD2/3 沿用 Single regular/injected channel 模式，监测表中单一通道。
3. 初始化 High=4095、Low=0，过滤为 None，与原生成配置一致；这是生成阶段的占位设置，不是完成后的运行保护阈值。
4. 原 ADC2 AWD2 的 `ITMode=ENABLE`，但原 NVIC 未启用 ADC1_2 中断。目标以 HRTIM 硬件保护为主，可将五个 AWD 的 CPU interrupt 均关闭，保留 AWD 硬件检测和 HRTIM 内部路由；若另外启用 ADC 中断，必须增加清标志处理。

应用代码 `Protection::configAWDG()` 会写 ADC1/ADC2 的 TR1/TR2。原工程对 ADC1 AWD3 的 TR3 写入被注释，初始化后 IR 的保护阈值可能仍是全量程。新板必须核对三路电流的双向阈值、实际零点、ADC AWD2/3 阈值编码以及 `TR3` 的赋值，不能把原十六进制常数当作已经标定好的新板阈值。

原 OVP_A=29.0 V、OVP_B=30.5 V 来自 `Config.hpp`，电流保护限值也应由新板采样比例与偏移换算。配置完通道并不意味着保护已经生效；必须检查运行时阈值寄存器及故障输出。

## 8. 配置 ADC4：温度和辅助电源

路径：**Analog > ADC4**。

| 参数 | 设置 |
|---|---|
| ADC clock | Synchronous /4 |
| Resolution / alignment | 12 bits / Right |
| Scan / Number of conversions | Enable / 2 |
| Continuous / Discontinuous / Oversampling | 全部 Disable |
| Trigger | Software start，无外部触发边沿 |
| DMA Continuous Requests | Enable |
| Overrun / EOC | Overwritten / Single conversion |
| Rank1 | IN5 / PB15，247.5 cycles，温度 |
| Rank2 | IN4 / PB14，92.5 cycles，辅助电源 |

保留 `rawData4[1]` 对应辅助电源的布局。不要将 Rank1/Rank2 互换。

## 9. 配置三个运放与参考缓冲

路径：**Analog > OPAMP2 / OPAMP3 / OPAMP4**。

| 参数 | OPAMP2 | OPAMP3 | OPAMP4 |
|---|---|---|---|
| Mode | Follower | Follower | Follower |
| Non-inverting input | IO2，PB0 | IO2，PA1 | IO0，PB13 |
| Output | PA6 | PB1 | PB12 |
| Power mode | High speed | High speed | Normal speed |
| Internal Output | Disable | Disable | Disable |
| Timer Controlled Mux | Disable | Disable | Disable |
| User trimming | Factory | Factory | Factory |

`Internal Output=Disable` 是保留原外部 VOUT 路径，不能理解成关闭运放。PA6/PB1 同时启用对应的外部 VOUT ADC 通道。若改成内部输出模式，ADC 通道会改变，不属于本文方案。

OPAMP1 保持关闭，否则 PA2/PA3 会被重新占用。OPAMP4 的连接为：VREF+ 20 脚 -> 外部连线 -> PB13 -> OPAMP4 -> PB12 -> INA240 REF2。INA240 REF1 仍按原图接地。

## 10. 配置 COMP2 与 COMP3

路径：**Analog > COMP2 / COMP3**。

| 参数 | COMP2 | COMP3 |
|---|---|---|
| Positive input | IO1，PA7，IB_PCM | IO1，PA0，IA_PCM |
| Negative input | DAC1 CH2 | DAC1 CH1 |
| Output polarity | Non-inverted | Non-inverted |
| Hysteresis | None | None |
| Blanking source | None | None |
| EXTI trigger mode | None | None |
| External output | PB9，AF8 | PB7，AF8 |

PB7/PB9 输出可保留为测试点；真正触发主 PWM 的是到 HRTIM 的内部路由，不需要通过外部跳线再绕回 MCU。COMP6 关闭。

## 11. 配置 DAC1 的两路锯齿波

路径：**Analog > DAC1**。CH1、CH2 均选择外部引脚和内部外设连接，保留 PA4/PA5；参数中对应 `DAC_CHIPCONNECT_BOTH`。

| 参数 | Channel 1 | Channel 2 |
|---|---|---|
| Output pin | PA4 | PA5 |
| Output buffer | Enable | Enable |
| High frequency interface | Above 160 MHz | Above 160 MHz |
| Sample and hold | Disable | Disable |
| Trigger / Reset trigger | HRTIM RST TRG2 | HRTIM RST TRG1 |
| Trigger2 / Step trigger | HRTIM STEP TRG2 | HRTIM STEP TRG1 |
| Wave generation | Sawtooth | Sawtooth |
| Polarity | Decrement | Increment |
| Reset data | 2300 | 2300 |
| Step data | 500 | 20 |
| DMA double data | Disable | Enable |
| Signed format | Disable | Enable |
| Trimming | Factory | Factory |

原 `hrtim.c` 与 DAC 触发是配套的，不要把 RST TRG1/TRG2 对调。运行时 `PowerControl::setInductorCurrent()` 还会调用 `HAL_DACEx_SawtoothWaveGenerate()` 更新锯齿初值和步长（代码中步长为 180），因此本表的 2300/500/20 仅为启动初始化值。

## 12. 配置 HRTIM1 主功率控制

路径：**Timers > HRTIM1**。启用 Master Timer、Timer A 输出 TA1/TA2、Timer B 输出 TB1/TB2。Timer E 及其 DMA 均关闭。保持独立四路 HRTIM 输出，不要改成普通 TIM1 PWM。

### 12.1 Master Timer

| 参数 | 设置 |
|---|---|
| Period | 21760 |
| Prescaler ratio | MUL32 |
| Mode | Continuous |
| Repetition counter | 3，即 4-1 |
| Compare1 | 4584，即 5000-416 |
| Compare2 | 10880 |
| Compare3 | 12152，即 15000-2848 |
| Master preload | Disable |
| Update gating | Independent |
| Repetition update | Disable |
| Start/reset on sync | Disable / Disable |
| Half / Interleaved mode | Disable / Disable |
| Master DMA | None |
| DAC synchronization | None |

原 `.ioc` 的 Master InterruptRequests 为 `MUPD`，但应用代码启用并清除的是 `MREP`。目标调整：勾选 **Master repetition interrupt**，取消不用的 Master update interrupt，保证与 `HRTIM1_Master_IRQHandler()` 清除 `MREP` 的实现一致，避免中断源与清除标志不匹配。

按当前 170 MHz 时钟、MUL32、21760 周期推算，PWM 约 250 kHz，4 周期一次重复中断约 62.5 kHz。原代码部分注释仍写 136 kHz/17 kHz，不能用这些旧注释代替当前寄存器参数；最终以生成代码和示波器测量为准。

### 12.2 ADC Trigger

在 HRTIM 的 ADC Trigger 配置中填入：

| 项目 | Trigger 1 | Trigger 2 |
|---|---|---|
| Update source | Master | Master |
| Event source | Master Compare1 | Master Compare3 |
| Postscaler | 0 | 0 |

保留原两路触发配置；本文的 ADC1 regular sequence 使用 Trigger1，Trigger2 不要误选成 ADC1 的第二个扫描触发源。

### 12.3 Timer A 与 Timer B

| 参数 | Timer A | Timer B |
|---|---|---|
| Period / Prescaler | 21760 / MUL32 | 21760 / MUL32 |
| Repetition counter / Mode | 0 / Continuous | 0 / Continuous |
| Counting | Up | Up |
| Reset trigger | Master period | **Master Compare2** |
| Update trigger | Master | Master |
| Preload / Repetition update | Enable / Enable | Enable / Enable |
| Reset update | Disable | Disable |
| Push-pull | Disable | Disable |
| Half / Interleaved mode | Disable / Disable | Disable / Disable |
| Start/reset on sync | Disable / Disable | Disable / Disable |
| Update gating | Independent | Independent |
| Dead-time insertion | Enable | Enable |
| Delayed protection | Disable | Disable |
| Fault enable | Fault1～Fault5 全部 | Fault1～Fault5 全部 |
| Fault lock | Read/write | Read/write |
| Per-timer IRQ / DMA | None / None | None / None |
| GreaterCMP1 / GreaterCMP3 | Equal / Equal | Equal / Equal |
| Dual-channel DAC enable | Enable | Enable |
| Dual-channel DAC reset / step | Counter / Compare2 | Counter / Compare2 |
| Compare1 | 0 | 0 |
| Compare2 | 1088 | 1088 |
| Compare3 | 19000 | 8000 |
| Compare4 | 2176 | 2176 |

**Timer B 的复位源是 Master Compare2，形成与 A 的错相时序。不要将 A/B 都设成 Master period。** 运行时模式状态机还会更新部分 Compare3/Compare4，生成时仍先保留上表初值。

### 12.4 External Events

Event prescaler 选择 DIV1。这里的 External Event 是 HRTIM 的事件通道名称，事件源可来自芯片内部；不要因为名字里有 External 就去分配 GPIO。

| 事件 | Source | Polarity | Sensitivity / Fast mode |
|---|---|---|---|
| EEV1 | ADC1 AWD1 | High | Level / Disable |
| EEV2 | ADC1 AWD2 | High | Level / Disable |
| EEV3 | ADC1 AWD3 | High | Level / Disable |
| EEV4 | ADC2 AWD1 | High | Level / Disable |
| EEV5 | ADC2 AWD2 | High | Level / Disable |
| EEV6 | COMP2_OUT | Low | Level；无输入滤波 |
| EEV8 | COMP3_OUT | Low | Level；无输入滤波 |

EEV7、EEV9、EEV10 不用于本方案。Timer A 的 EEV6、Timer B 的 EEV8 设置为 **Blanking by Compare4**，Latch Disable。没有使用的各 Timer 事件过滤配置保持关闭。

### 12.5 Fault1～Fault5

Fault prescaler 设 DIV1，五路都使用 **EEV input / internal event** 来源，不启用外部 FLT GPIO。

| Fault | 对应事件 | Filter |
|---|---|---|
| Fault1 | EEV1 / ADC1 AWD1 | Filter 3 |
| Fault2 | EEV2 / ADC1 AWD2 | Filter 3 |
| Fault3 | EEV3 / ADC1 AWD3 | Filter 6 |
| Fault4 | EEV4 / ADC2 AWD1 | Filter 3 |
| Fault5 | EEV5 / ADC2 AWD2 | Filter 9 |

Polarity=High，Lock=Read/write。沿用原 Fault mode enabled、Counter threshold=0、Reset mode=Unconditional、Blanking source=Reset aligned；保留原 Fault blanking enable 设置。不同 CubeMX 版本若未显示这些字段，生成后对照 `HAL_HRTIM_FaultConfig()`、`FaultCounterConfig()`、`FaultBlankingConfigAndEnable()` 与 `FaultModeCtl()` 的参数核对，不要用关闭 Fault 来消除配置警告。

### 12.6 死区与输出

| 参数 | A/B 目标值 |
|---|---|
| Dead-time prescaler | MUL8 |
| Rising / Falling value | 40 / 40 |
| Rising / Falling sign | Positive / Positive |
| Value/sign lock | Write allowed |
| Output polarity | High |
| Idle mode / level | None / Inactive |
| Fault level | Inactive |
| Chopper | Disable |
| Burst entry | Regular |

| 输出 | Set sources | Reset sources |
|---|---|---|
| TA1 / PA8 | Timer A Compare3 + EEV6 | Timer A Compare1 |
| TA2 / PA9 | None | None |
| TB1 / PA10 | Timer B Compare3 + EEV8 | Timer B Compare1 |
| TB2 / PA11 | None | None |

TA2/TB2 的互补关系由启用的 HRTIM 死区插入逻辑形成，保留原输出设置，不要另行填一套普通 PWM Set/Reset。死区值 40 是寄存器单位，不是 40 ns；更换时钟或驱动器后需重新验证实际死区。

## 13. 配置 DMA

分别进入 ADC1、ADC4、TIM2 的 **DMA Settings**，保留以下三个请求：

| 参数 | ADC1 | ADC4 | TIM2_CH3 |
|---|---|---|---|
| DMA channel | DMA1_Channel1 | DMA2_Channel2 | DMA2_Channel1 |
| Request | ADC1 | ADC4 | TIM2_CH3 |
| Direction | Peripheral to memory | Peripheral to memory | Memory to peripheral |
| Peripheral increment | Disable | Disable | Disable |
| Memory increment | Enable | Enable | Enable |
| Peripheral / Memory width | Word / Word | Word / Word | Word / Word |
| Mode | Circular | Circular | Normal |
| Priority | Very High | High | Medium |
| DMAMUX synchronization / request generator | Disable | Disable | Disable |

删除 HRTIM1_E 请求。ADC1 的 Word 宽度不可改成 Half-word，否则 ADC1/ADC2 打包数据会错位。

原 `dma.c` 没有打开 DMA Channel NVIC。保留 ADC 轮询/固定时序读取时无需新增 DMA IRQ；如果启用当前被注释的 WS2812 更新，并依赖 DMA 完成回调停止 PWM，应另外开启 DMA2_Channel1 IRQ、调用 `HAL_DMA_IRQHandler(&hdma_tim2_ch3)`，核对完成回调可达。只生成 DMA 通道配置并不会让注释掉的灯带业务自动运行。

## 14. 配置 FDCAN3

路径：**Connectivity > FDCAN3**，引脚选 PB3 RX、PB4 TX。

| 参数 | 值 |
|---|---|
| Clock source / divider | PCLK1 170 MHz / DIV1 |
| Frame format / Mode | Classic CAN / Normal |
| Auto Retransmission | Disable，与原工程一致 |
| Transmit Pause / Protocol Exception | Disable / Disable |
| Nominal Prescaler | 17 |
| Nominal SJW | 1 |
| Nominal TimeSeg1 / TimeSeg2 | 7 / 2 |
| Nominal bitrate | 1 Mbit/s |
| Data Prescaler / SJW / Seg1 / Seg2 | 1 / 1 / 1 / 1，Classic 模式下不用于数据相位切换 |
| Standard filters / Extended filters | 1 / 0 |
| TX FIFO/Queue | FIFO operation |

位率校验：`170 MHz / (17 * (1 + 7 + 2)) = 1 Mbit/s`。CAN ID、滤波规则、接收通知和启动仍由 `CANcomm::init()` 等应用代码配置，不是填完此页就完成协议移植。

## 15. 配置 TIM1、TIM2、TIM6、TIM16

| 外设 | CubeMX 模式 | PSC | ARR | 其他设置 |
|---|---|---:|---:|---|
| TIM1 | Internal clock，PWM Generation CH2N | 16，即 17-1 | 2499 | PWM1，Pulse=0，AutoReloadPreload Enable，Repetition=0；PA12 |
| TIM2 | Internal clock，PWM Generation CH3 | 0 | 212，即 213-1 | PWM1，Pulse=0，AutoReloadPreload Disable；PB10；DMA 见第 13 节 |
| TIM6 | Internal timer | 169，即 170-1 | 249 | AutoReloadPreload Disable，TRGO Reset；4 kHz 系统 tick |
| TIM16 | Internal timer | 0 | 65535 | AutoReloadPreload Disable；无引脚；测量中断耗时 |

TIM1 输出极性 High，N 极性 High，OC idle Reset，OCN idle Set，Fast Disable；dead-time=0、Break/Break2 Disable、OSSR/OSSI Disable、Automatic Output Disable。蜂鸣器实际频率与占空比由应用更新，这不是主功率级的死区设置。

原 TIM3/TIM20 均为 PSC=0、ARR=212 的基本定时器，本次已检索的应用中没有发现其启动用途。首次迁移可保留初始化以缩小差异，均不占额外 GPIO；后续确认没有其他引用再删。TIM5 随 FSK 删除，TIM8 随 ASK/测试删除。

## 16. 配置 NVIC 和 Project Manager

### 16.1 NVIC

路径：**System Core > NVIC**，Priority Group 选择 Group4。

| 中断 | 开启 | 抢占优先级 | 子优先级 | 处理函数归属 |
|---|---|---:|---:|---|
| HRTIM1 Master | 是 | 0 | 0 | `PowerManager.cpp` 自定义 |
| HRTIM1 Fault | 是 | 0 | 0 | `PowerManager.cpp` 自定义 |
| FDCAN3 IT0 | 是 | 1 | 0 | `Communication.cpp` 自定义 |
| TIM6_DAC | 是 | 2 | 0 | `stm32g4xx_it.c`，调用 HAL TIM 和 DAC handler |
| SysTick | 是 | 15 | 0 | HAL tick |
| ADC1_2 | 不新增 | - | - | 本文采用 AWD 到 HRTIM 的硬件保护 |
| TIM20 UP / TRG_COM | 仅保留 TIM20 时按原设置 | 2 | 0 | 原 HAL handler |

在 NVIC 的 Code Generation 选项中，HRTIM Master、HRTIM Fault、FDCAN3 IT0 不重复生成同名 IRQ handler；或者合并到唯一实现。使能 NVIC 和是否让 CubeMX 生成 handler 是两件事。若应用中有一个 handler，同时生成目录里又有一个，就会出现重复定义；若只保留 HAL 默认空处理，则会丢失应用控制逻辑。

### 16.2 Project Manager

1. 新工程名与路径使用第 2 节独立目录。
2. Firmware package 尽量使用原 FW_G4 V1.6.1；用其他版本时重新核对各初始化结构字段。
3. Toolchain 选 Makefile，保持原构建习惯；若选 CubeIDE，需额外接入 C++ 应用与链接设置。
4. Heap=0x200、Stack=0x400，先沿用原值；随后依据实际栈使用量评估。
5. Code Generator 勾选按外设生成独立 `.c/.h` 文件、保留 USER CODE、备份既有生成文件。
6. Advanced Settings 中 FDCAN、HRTIM、TIM 的 Register Callback 开启；生成后检查三个 `USE_HAL_*_REGISTER_CALLBACKS` 宏均为 1。
7. 初始化顺序确保 DMA 时钟先于 ADC/TIM DMA 初始化，所有外设初始化完成后才调用应用 `systemStart()`。
8. 保存 `.ioc`，确认没有红色引脚冲突，再 Generate Code。

## 17. 生成后必须完成的应用迁移

这些操作不是 CubeMX 图形配置能自动完成的。本次用户需求仅为文档，以下是后续移植清单，而非宣称已经修改完成。

### 17.1 真正关闭无线充电条件编译

- `Config.hpp` 的 `WPT_COMM_TEST_MODE` 当前读到为 0；继续保持 0。
- `Calibration.hpp` 有多处 `#define WPT_HARDWARE`，包括顶层及硬件 ID 分支。确保本次选中的 CBT6 配置不再定义它。注意 `#define WPT_HARDWARE 0` 仍会满足 `#ifdef WPT_HARDWARE`，应取消定义或重构条件。
- 清理 `ASKcomm::init()`、`askLoop()`、TIM8 测试调用及旧 COMM 引脚访问。
- 删除 OPAMP1/COMP6/TIM5/TIM8 的初始化、句柄引用和对应启动调用。
- `ADC::initAnalog()` 中移除 OPAMP1 的校准/启动，保留 OPAMP2/3/4、DAC1 CH1/CH2、COMP2/COMP3。
- `HRTIM::startTimer()` 里原本无条件启动 Timer E DMA。必须删除该调用，而不只是取消 WPT 宏。
- 处理 `enableOutputE()`、`disableOutputE()`、E 路 DMA buffer 及头文件声明。删除生成的 E 资源后不能残留无条件引用。
- CAN 反馈中 WPT 状态应为关闭，不继续报告充电中；保留现有 CAN 帧格式。

### 17.2 保持 DMA 解包与保护一致

- `HRTIM_INT_SCALER` 当前为 4，ADC1 双模式 DMA 长度为 `4 * HRTIM_INT_SCALER = 16` 个 Word。
- `ADC::updateADCmf()` 继续按 4 个 Word 一组累加；只使用新布局的 IA、IR、VA、IB、VB。
- 第 4 个 Word 不再解释为 VWPT/IWPT；不使用重复样本产生无线充电功率。
- 更新 ADC 看门狗所监测的通道，核对 `configAWDG()` 的运行时阈值与 TR3。
- 暂时沿用标定系数只能用于检查连线；新芯片和改板后的电压、电流零点与增益需要重新测量。

### 17.3 保留自定义实时执行与芯片身份配置

- 保留 C++ 源文件、头文件路径、编译选项及启动入口；纯 CubeMX 生成工程不会自动包含全部 `.cpp` 业务代码。
- 保留 `.code_in_ram` 函数段及对应链接/启动复制机制。新工程的默认链接脚本不能假定与原工程自定义段等价。
- 原 `HRTIM1_Master_IRQHandler()` 清 `MREP`，必须和第 12 节的 Master repetition IRQ 一致；避免同时启用无人清除的 `MUPD`。
- 新芯片 UID 与旧芯片不同。更新 `Calibration.hpp` 中匹配的 UID/硬件档案，否则 `Protection::checkHardwareUID()` 可能一直停在蜂鸣等待循环。
- CBT6 与 RBT6 使用相同 G474 内核/外设系列宏，但要核对 128 KB Flash 和各 RAM 区域、链接脚本、自定义 RAM 执行段；不能仅依据旧文件名推断链接配置正确。

## 18. 生成结果核验与上板顺序

### 18.1 对照生成代码

| 文件 / 项目 | 必须看到的结果 |
|---|---|
| 新 `.ioc` | CPN=STM32G474CBT6，Package=LQFP48 |
| ADC1 Rank | 3、4、12、12 |
| ADC2 Rank | 14、3、3、3 |
| ADC4 Rank | 5、4 |
| ADC1 AWD1/2/3 | 12、3、4 |
| ADC2 AWD1/2 | 3、14 |
| ADC GPIO 初始化 | PA2、PA3、PB11；无旧 PC1/PC2/PC3/PC4 分配 |
| OPAMP | 只有 2、3、4；对应 IO2、IO2、IO0 |
| COMP | 只有 2、3；负输入为 DAC1 CH2、CH1 |
| HRTIM Timer B | `ResetTrigger = HRTIM_TIMRESETTRIGGER_MASTER_CMP2` |
| HRTIM Master | Repetition counter=3，应用使用 MREP |
| HRTIM/DMA | 无 E 路输出、无 E 路 DMA 启动 |
| FDCAN | PB3/PB4，PCLK1，17/7/2，Classic CAN |
| Callback 配置 | TIM/FDCAN/HRTIM 相关宏为 1 |
| IRQ handler | 每个中断向量只有一份实现 |
| USER CODE | 原控制、采样、保护与 CAN 业务已接回 |

CubeMX 中 PB1、PA6 被显示为 Shared Analog 是正常现象；PA2/PA3 则不能再挂 OPAMP1，PB11 不能再挂 COMP6。

### 18.2 首次上板核验

1. 编译通过后，先仅使能逻辑电源并保持功率 PWM 输出关闭。
2. 测量 VREF+、PB13、PB12：本设计目标约 2.9 V；确认 INA240 零电流输出约 1.45 V，并检查实际前端连接。
3. 用已知输入逐路核对 IA、IR、VA、IB、VB、辅助电源、温度的 ADC 原始值和换算值，确认不存在通道串位。
4. 验证 CAN 1 Mbit/s 通信和新芯片 UID 配置，排除启动等待状态。
5. 在受控条件下检查 HRTIM A/B 的错相、极性与死区，再验证五路 AWD -> Fault 的关断动作。
6. 确认硬件保护与采样均正确后，再接入正常 Buck-Boost 控制流程。

## 19. 常见问题定位

| 现象 | 优先检查 |
|---|---|
| PA2/PA3 无法选 ADC 或报冲突 | OPAMP1 是否仍启用 |
| PB11 无法选 ADC2_IN14 | COMP6 或 OPAMP4 的输入是否被误选到 PB11 |
| PB1/PA6 ADC 值不对 | 运放是否已启动，Internal Output 是否误设 Enable，ADC Rank 是否正确 |
| 三路电流或两路电压互相串位 | ADC Rank、双 ADC Word DMA、解包偏移 |
| 参考电压异常或电流零点异常 | VREFBUF 模式、PB13 外部连接、PB12 的 VREF 网络、OPAMP4 启动 |
| 一进入 HRTIM 中断就不再返回正常流程 | MUPD/MREP 中断源与清标志不匹配，或重复默认 handler |
| 能采样但故障不关断 | AWD 监测通道、运行阈值、EEV 路由、Fault mode、A/B Fault enable |
| 新板一直提示蜂鸣无法启动 | Hardware UID 检查及相应硬件 ID 档案 |
| 删除 E 路后编译/启动失败 | 无条件 E 路 DMA 启动、buffer/句柄引用、旧 WPT 宏 |
| 使用新 CubeMX 后行为变化 | HAL 版本、重生成覆盖应用、回调宏与自定义 IRQ、时钟设置 |

## 20. 配置依据

- 本工程 `RM2025-PowerControlBoard.ioc`：引脚、时钟、DMA、HRTIM、DAC、CAN、定时器及原版本设置。
- 本工程 `Core/Src/*.c`、`PowerManager.cpp`、`UserTask.cpp`：补全 `.ioc` 隐含默认值、运行时阈值、启动顺序和自定义业务。
- 用户提供的 CBT6 原理图：PA2=IA、PA3=IR、PB11=IB，其余保留功能按本文映射。
- [ST STM32G474 数据手册](https://www.st.com/resource/en/datasheet/stm32g474cb.pdf)：LQFP48 脚号和模拟/复用功能。
- [ST CubeMX 官方导入操作说明](https://dev.st.com/stm32cube-docs/stm32cubemx/6.18.0/en/docs/markup/CubeMX_UserManual/chapters/11_11_tutorial_1_from_pinout_to_project_c_code_generation_using_an_mcu_of_the_stm32f4_series.html)：跨 MCU 导入配置；本文菜单以原 6.13.0 布局为参照，其他版本名称可能不同。
