# RM27 PowerControl CBT6 应用

当前版本用于采样和 CAN 联调。**功率 PWM 已锁定**，HRTIM 计数器仍运行以产生 ADC 触发。启动时关闭 TA1、TA2、TB1、TB2。唯一的功率输出启动入口检查编译期常量 `boardCalibrated`，当前为 `false`。CAN 使能、清错、按键和自动恢复均不能解除该锁定。TIM1 蜂鸣器仍可发声。

## 功能位置

| 文件 | 职责 |
|---|---|
| [UserTask.cpp](Src/UserTask.cpp) | C 入口 systemStart、模拟外设启动、TIM6 的 4 kHz 调度及 500 Hz 反馈 |
| [PowerManager.cpp](Src/PowerManager.cpp) | HRTIM 主中断和故障中断、采样滤波、Buck / Boost 状态机、PCM 电流控制、功率限制、保护和电容估算 |
| [Sampling.hpp](Inc/Sampling.hpp) | ADC1/2 数据解包，五个模拟看门狗的寄存器值换算 |
| [Calibration.hpp](Inc/Calibration.hpp)、[Config.hpp](Inc/Config.hpp) | 板卡 UID、标定数据、输出授权条件及控制参数 |
| [Communication.cpp](Src/Communication.cpp)、[CanFrames.hpp](Inc/CanFrames.hpp) | FDCAN3 过滤、接收、反馈、限功率、通信超时 |
| [Interface.cpp](Src/Interface.cpp)、[Utility.cpp](Src/Utility.cpp) | 按键、蜂鸣器、WS2812 接口、增量 PID |

原工程关闭的 WS2812 刷新仍关闭。ADC4 保留温度原始值和辅助电源采样，未加入未标定的摄氏度换算或过温保护。已去掉无线充电采样、ASK、FSK、Timer E 和相关 DMA。旧工程的其他硬件档案未随板移入。

## 调试变量

| 观察项 | 含义 |
|---|---|
| `sysData.hardwareUID[0..2]` | 实际芯片的三个 UID 字。未配置时仍进入采样和通信 |
| `sysData.uidMatches`、`sysData.outputAuthorized`、`psData.outputABEnabled` | 当前版本均应为 false |
| `adcData.sampleBlocks`、`adcData.missingBlocks` | 收到的完整 DMA 块数及缺失次数。前者应递增，后者持续增长时检查触发和 DMA |
| `adcData.rawData12` | 16 个 32 位字，每四字一组。低半字为 IA、IR、VA、重复 VA，高半字为 IB、重复 VB、VB、重复 VB |
| `adcData.tempData[0..4]` | IA、IR、VA、IB、VB 四次采样之和的平滑值。名称沿用旧标定代码，与温度无关 |
| `adcData.temperatureRaw`、`adcData.vAux` | PB15 原始码和 PB14 引脚换算电压 |
| `rxData1`、`ctrlData.refLoop.isConnected` | 最近有效指令及连接状态 |
| `errorData.errorCode`、`errorData.errorLevel`、`psData.IRQload` | 故障位、故障等级及主中断耗时占比估算 |

当前五路系数借用旧板 512 档案，仅供核线。电压、电流和 CAN 功率值均未经过新板标定。标定输入是四次采样之和，IR 另有方向取反。ADC1 TR1、ADC2 TR1 分别对应 VA、VB。ADC1 TR2、ADC1 TR3、ADC2 TR2 分别按原配置中的 OCP_CHASSIS、OCP_REFEREE、OCP_CAPARR 暂算 IA、IR、IB 双向窗口。实际限值和方向待核对。

## CAN

使用 FDCAN3 标准数据帧，Classic CAN，1 Mbit/s，8 字节，小端序。接收 ID 为 `0x061`，默认反馈 ID 为 `0x051`，请求新格式时使用 `0x052`。两种反馈沿用原工程的字段布局。状态字节 bit 7 表示实际输出，锁定时为 0。bit 5～4 固定为 01，表示无线充电关闭。锁定时可用功率上限不叠加电容额外功率。

## 构建与验证

在项目根目录使用 PowerShell 执行。主机测试使用本机 g++，固件构建使用 arm-none-eabi 工具链。

```powershell
foreach ($mode in 'Debug','Release') {
    cmake --preset $mode
    if ($LASTEXITCODE) { throw 'CMake configure failed' }
    cmake --build "build/$mode" --parallel
    if ($LASTEXITCODE) { throw 'Build failed' }
    python USER/Tests/verify_locked.py "build/$mode/RM27_PowerControl_V0.1.elf"
    if ($LASTEXITCODE) { throw 'Firmware verification failed' }
}
g++ -std=c++14 -O2 -IUSER/Inc USER/Tests/DataTest.cpp -o build/DataTest.exe
if ($LASTEXITCODE) { throw 'Host test build failed' }
& ./build/DataTest.exe
if ($LASTEXITCODE) { throw 'Host test failed' }
```

固件检查核对启动入口、四个向量的位置、主中断的 RAM 复制范围及 HRTIM 输出启动函数是否已从锁定固件中移除。主机测试核对采样解包、看门狗窗口、CAN 帧布局与编码。两类测试都未测量板上信号。

CubeMX 重新生成后，核对 `Core/Src/main.c` 的 USER CODE 2 仍调用 `systemStart()`，根 CMakeLists 仍包含 USER 源文件，链接脚本保留 `.code_in_ram` 和相邻的 `.data`。启动汇编通过原有的 `_sidata`、`_sdata`、`_edata` 一次复制两段。生成代码不要重复定义 USER 的 HRTIM 和 FDCAN 中断。

目前未烧录或进行板级测试。解锁前仍需核实新板 UID、五路标定、限值、参考电压、实测时序及五路故障关断。仅填写 UID 不会解除编译期锁定。
