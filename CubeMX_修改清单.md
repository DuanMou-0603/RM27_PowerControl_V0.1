# RM27 PowerControl V0.1 的 CubeMX 修改清单

打开当前目录的 [RM27_PowerControl_V0.1.ioc](RM27_PowerControl_V0.1.ioc)，直接在现有工程上修改。工程记录的版本为 CubeMX 6.14.1、FW_G4 V1.6.3，目标器件为 STM32G474CBT6TR / LQFP48。本文按[原指南](STM32G474CBT6_CubeMX_Guide.md)核对了当前配置和生成代码。菜单名称可能略有差异，文中的行号均指修改前的文件。

**更新记录**　已将第 1～5 节的配置写入当前 `.ioc`，并在临时目录通过 CubeMX 生成和 CMake Debug 编译链接。原配置保存在 `RM27_PowerControl_V0.1.ioc.bak`。保留 CMake 和 FW_G4 V1.6.3，PB2 已释放为未分配状态。下文的原值和行号对应修改前的源码，供复核时使用。

**应用迁移更新**　当前项目已同步生成的 Core，并接入 [USER 应用和测试](USER/README.md)。下文保留迁移前的问题和操作路径，供重新生成时复查。功率输出已锁定，实板验证待完成。

## 1. HRTIM1 的 A、B 两组都要启用死区

进入 **Pinout & Configuration → Timers → HRTIM1 → Parameter Settings**。分别展开 **Timer A / TA1 & TA2** 和 **Timer B / TB1 & TB2**，每组都按下表设置。

| 参数 | Timer A | Timer B |
|---|---|---|
| Dead Time Insertion | Enable | Enable |
| Dead Time Configuration | 选择 Timer A | 选择 Timer B |
| Prescaler | MUL8 | MUL8 |
| Rising Value / Falling Value | 40 / 40 | 40 / 40 |
| Rising Sign / Falling Sign | Positive / Positive | Positive / Positive |
| 上升、下降数值及符号锁定 | 均允许写入 | 均允许写入 |

若界面显示十六进制，40 填为 `0x28`。先打开插入开关，再展开死区参数。当前 [hrtim.c](Core/Src/hrtim.c) 第 276～286 行将关闭状态用于 A、B 两组，第 338 行只给 B 写入了死区参数。**仅看到 B 的两个 40 仍不合格。**

保留 A 的 Reset Trigger 为 Master Period，B 为 Master Compare2。保留 TA2、TB2 的 Set / Reset 为 None，A、B 的 Fault1～5 全部启用，四路 Fault Level 均为 Inactive。

**生成后检查**　在 `hrtim.c` 搜索 `DeadTimeInsertion`，确认 A、B 调用 `HAL_HRTIM_WaveformTimerConfig` 时均使用 `HRTIM_TIMDEADTIMEINSERTION_ENABLED`。搜索 `HAL_HRTIM_DeadTimeConfig`，应分别找到 `TIMER_A` 和 `TIMER_B`。CubeMX 可能复用同一配置结构体，赋值只出现一次也可以。

## 2. SYS 打开内部 VREFBUF

进入 **System Core → SYS**，在 Mode 中选择内部电压参考，再在 Parameter Settings 中核对以下设置。

- [ ] VREFBUF Mode 选 Internal Voltage Reference / Internal Mode。
- [ ] Voltage Reference Scale 选 SCALE2，目标约 2.9 V。
- [ ] High Impedance 选 Disable。
- [ ] 保留 Serial Wire、SysTick 和已关闭的 UCPD Dead Battery Signals。

当前 PB13 的 `VREFBUF` 是引脚标签。保留 PB13 为 OPAMP4_VINP、PB12 为 OPAMP4_VOUT。当前 [stm32g4xx_hal_msp.c](Core/Src/stm32g4xx_hal_msp.c) 未启用内部参考。

**生成后检查**　在 `Core/Src` 中应能找到 `SYSCFG_VREFBUF_VOLTAGE_SCALE2`、`HAL_SYSCFG_EnableVREFBUF` 和 `SYSCFG_VREFBUF_HIGH_IMPEDANCE_DISABLE`。另需对照实际板卡确认 VREF+ 与 PB13 的外部连接。

## 3. ADC1、ADC2 修改连续 DMA 请求和两个看门狗上限

### 3.1 ADC1 连续 DMA 请求

进入 **Analog → ADC1 → Parameter Settings**，把 **DMA Continuous Requests** 从 Disable 改为 **Enable**。当前 [adc.c](Core/Src/adc.c) 第 64 行为 `DISABLE`。DMA Settings 中的 Circular 已正确，两个设置需要分别检查。

| 参数 | ADC1 | ADC2 |
|---|---|---|
| DMA Continuous Requests | **Enable** | 保留 Disable |
| Continuous Conversion Mode | 保留 Disable | 保留 Disable |
| Rank 1～4 | 3、4、12、12 | 14、3、3、3 |

保留双 ADC Regular Simultaneous、12/10-bit 打包、1 cycle 延迟、ADC1 的 HRTIM TRG1 上升沿触发。ADC1 的 DMA1 Channel1 保留 Circular、Word / Word，不给 ADC2 增加 DMA。ADC4 的通道顺序保留 5、4。

### 3.2 模拟看门狗

分别进入 **Analog → ADC1 / ADC2 → Parameter Settings → Analog Watchdog**。按看门狗编号和物理通道定位，逐项核对。

| 看门狗 | 信号 | 通道 | High Threshold | Low Threshold |
|---|---|---|---|---|
| ADC1 AWD1 | VA | IN12 | 保留 4095 | 0 |
| ADC1 AWD2 | IA | IN3 | 保留 4095 | 0 |
| ADC1 AWD3 | IR | IN4 | **0 改为 4095** | 0 |
| ADC2 AWD1 | VB | IN3 | 保留 4095 | 0 |
| ADC2 AWD2 | IB | IN14 | **0 改为 4095** | 0 |

保留五路 IT Mode 为 Disable、Filtering 为 None，ADC2 AWD3 保持关闭。当前 `adc.c` 第 149、252 行将两路上限置为 0。重新生成后，按每次 `HAL_ADC_AnalogWDGConfig` 调用前的有效赋值核对，注意相邻看门狗可能复用阈值。

**4095 / 0 仅供初始化占位。** 应用启动时还需依据实测标定写入运行阈值，尤其要检查 ADC1 的 TR3。不要将全量程占位值当作已生效的过流、过压保护。

## 4. 设置 Master 重复中断和 HAL 回调

1. 进入 **Timers → HRTIM1 → Parameter Settings → Master Timer**，找到 **Interrupt Requests**。若先显示请求数量，选 1，再选 **Master Repetition Interrupt (MREP)**。保持 **Master Update Interrupt (MUPD)** 关闭。保留 Repetition Counter = 3、Repetition Update = Disable。当前 `hrtim.c` 第 217 行为 `HRTIM_MASTER_IT_NONE`，生成后应为 `HRTIM_MASTER_IT_MREP`。
2. 进入 **System Core → NVIC**。已有的 HRTIM1 Master 和 Fault 优先级均为 0，FDCAN3 IT0 为 1，TIM6_DAC 为 2，SysTick 为 15，均保留。按指南的固定时序采样方案，可取消额外开启的 **DMA2 Channel2** 中断。保留 ADC4 的 DMA 请求。若后续使用 ADC4 DMA 完成回调，则保留该中断及其处理函数。
3. 进入 **Project Manager → Advanced Settings → Register Callback**，将 FDCAN、HRTIM、TIM 均设为 Enable。当前仅 TIM 开启。生成后在 [stm32g4xx_hal_conf.h](Core/Inc/stm32g4xx_hal_conf.h) 确认下列三个宏均为 `1U`。

```c
#define USE_HAL_FDCAN_REGISTER_CALLBACKS  1U
#define USE_HAL_HRTIM_REGISTER_CALLBACKS  1U
#define USE_HAL_TIM_REGISTER_CALLBACKS    1U
```

**迁移前缺少的三份中断实现已接回 USER。** [启动文件](startup_stm32g474xx.s) 第 492、510、552 行将以下三个向量弱绑定到死循环。链接时 USER 中的强符号会覆盖默认弱符号。

| 向量 | 按指南接回的应用文件 |
|---|---|
| `HRTIM1_Master_IRQHandler` | PowerManager.cpp，处理并清除 MREP |
| `HRTIM1_FLT_IRQHandler` | PowerManager.cpp，处理故障 |
| `FDCAN3_IT0_IRQHandler` | Communication.cpp，处理 CAN 接收 |

计划接回上述自定义函数时，在 **NVIC → Code Generation** 保持这三项的 Generate IRQ handler 关闭。每个向量最终应有一份有效实现。接回之前不要启动对应中断源。TIM6_DAC 继续使用当前生成的 TIM 和 DAC 处理函数。

## 5. GPIO 和工程生成选项

- [ ] **System Core → GPIO → PC13 (BTN)** 中将 GPIO Pull-up/Pull-down 从 No pull 改为 **Pull-up**。生成后核对 [gpio.c](Core/Src/gpio.c) 中 BTN 使用 `GPIO_PULLUP`。
- [ ] **Analog → ADC2** 中取消额外选中的 **IN12 / PB2**，按指南将闲置 PB2 设为 GPIO_Analog、No pull。当前 PB2 未加入扫描序列。**保留 ADC1 的 IN12 / PB1**，它用于 VA。若新板确实增加了 PB2 采样，需另行设计扫描和解包。
- [ ] **Project Manager → Code Generator** 中勾选备份既有生成文件，当前 `BackupPrevious=false`。保留按外设生成独立文件、保留 USER CODE。生成前另存一份当前 `.ioc` 便于对照。
- [ ] 当前使用 CMake 和 FW_G4 V1.6.3。原指南偏好 Makefile 和 V1.6.1。为沿用本工程的构建方式，建议先保留现有工具链和固件包。若要求与原工程构建方式完全一致，再切换到 Makefile 并配置 C++ 源文件。

## 6. 保存并重新生成

按 **Ctrl+S** 保存，检查引脚冲突提示后点击 **Generate Code**。按第 1～5 节的检查点核对生成结果，再确认下列已正确的设置没有变化。

- [ ] HSE 配置为 25 MHz，SYSCLK 为 170 MHz。实际晶振频率仍需核实。
- [ ] OPAMP 仅启用 2、3、4，COMP 仅启用 2、3。DAC1 两路锯齿波分别为递减 2300/500、递增 2300/20。
- [ ] HRTIM Master 周期为 21760，Compare1～3 为 4584、10880、12152。EEV1～5 对应五路 AWD，EEV6 / EEV8 对应 COMP2 / COMP3。无 Timer E 及其 DMA。
- [ ] FDCAN3 使用 PB3/PB4、PCLK1、Classic CAN，预分频和两个时间段为 17/7/2。TIM1、TIM2、TIM6、TIM16 保留现有设置。
- [ ] [main.c](Core/Src/main.c) 中 `MX_DMA_Init()` 仍早于 ADC 和 TIM 初始化。

## 7. 当前迁移状态

应用入口、中断、C++ 构建和 RAM 代码段已接入。UID 和标定仍待实板确认，详见 [USER 迁移说明](USER/README.md)。重新生成后请运行其中的固件检查。
