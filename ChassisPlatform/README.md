# MedicineCar 底盘平台

从历史 `P20_M0G3519_Ramp` 复制并拆分出的 MSPM0G3519 工程。开发目录为 `F:\Projects\MedicineCar\ChassisPlatform`，原始历史工程只读。旧任务选择、确认、任务计时、任务流程、任务完成停车和 UART4 任务帧已移除。

## 当前行为

- 上电保持停机，灰度、编码器和陀螺仪继续采集。启动后持续自动巡线。
- SW2（PB0）：启动/停止切换。SW3（PB1）：停止，优先于启动切换。SW4/SW5 预留。按键使用原来的 20 ms 扫描、两次一致消抖。
- 按键与程序接口均调用现有巡线模块的 `Gray_Track_SetEnabled(true/false)`。只有实际启停状态变化时蜂鸣器短响 80 ms；重复调用不重复响。
- 保留启动 Ramp，每个巡线更新周期增加 0.005 的速度比例；按 10 ms 周期约需 2 秒达到完整目标。停止直接清零目标、PID 和 PWM；下次启动重新爬升。
- 默认基础速度为 **680 编码器计数/10 ms**，对应原工程采用 Ramp 的巡线速度。速度不是 m/s。可以通过程序设置为 50～1600；停车请调用停止接口。
- 终点状态沿用实际算法：D6～D11 中至少四路归一化黑线强度 ≥700。`g_lq_gray_end_marker_detected` 是当前检测状态，不锁存、不自动停车，也不触发声音。离开标记后恢复 false。上层需要记住曾经经过终点时，应自行锁存。
- **保留原有丢线行为：全白/丢线时继续以基础速度直行。** `g_lq_gray_line_detected` 供上层决定如何处理。初始化标定检查失败时拒绝启动。
- IPS200 显示系统运行时间、底盘启停、左右轮目标/实际速度、巡线偏差、偏航角，另显示 LINE/END、标定状态和基础速度。状态约每 100 ms 更新，逐字符刷新；运行时间为系统时钟，不是旧任务计时。

## 模块与接口

沿用原来的 main.c 和功能模块组织，不设置 Platform/Chassis 封装层，工程目录和 CCS 工程名保持不变。

| 模块 | 责任 |
| --- | --- |
| `main.c` | 直接初始化硬件，循环处理按键、巡线、IPS200 显示和无线遥测；无任务选择或任务状态机 |
| `Application/Gray_Track.c/.h` | 16 路灰度采集、归一化、巡线 PID、启停和终点状态；默认基础速度 680，不依赖任务号 |
| `Hardware/Motor.c`、`PID.c`、`Encoder.c`、`PWM.c`、`Algorithm/Ramp.c` | 保留双轮速度闭环、编码器、PWM 和 Ramp |
| `Hardware/Gyro.c` | UART7 偏航角和 Z 轴角速度采集 |
| `Driver/UART.c`、`Hardware/Wireless_UART.c` | 通用串口与 UART1 无线收发 |
| `System/ISR.c`、`Clock.c` | 10 ms 速度环、20 ms 按键扫描、1 ms 时钟和串口中断 |

初始化完成后，上层在主循环中直接使用已有模块接口：

```c
Gray_Track_SetBaseSpeed(680);
Gray_Track_SetEnabled(true);   // 巡线、电机启用，Ramp 从零开始
// MotorControl_IsEnabled() 查询是否实际启动；标定无效时拒绝启动。
// g_lq_gray_end_marker_detected 仅报告终点状态，不自动停车。
Gray_Track_SetEnabled(false);  // 停止巡线输出和电机，采集继续
```

这些启停接口只在主循环调用；中断只记录请求。不要同时从其他位置写电机目标。速度与编码器直接使用 `MotorControl_GetTargets()`、`Encoder_GetLatestSample()`，角度使用 `Gyro_GetYaw()`，灰度数据使用 Gray_Track.h 的现有变量，不再包装成统一状态结构。

持续运行 main.c 中的循环，不要加入长时间阻塞等待。速度环在定时中断运行，灰度巡线每至少 10 ms 更新；显示和无线遥测按 main.c 内的 100 ms、50 ms 周期调度。启停保留短响提示，重复设置同一状态不重复响。终点检测不会触发停止。

## 串口

三路均沿用 115200 baud、8N1 和原引脚配置。

| 端口 | 引脚 | 当前用途 |
| --- | --- | --- |
| UART1 | PB6 TX / PB5 RX，PB2 RTS | 保留无线收发，默认每 50 ms 发送一行巡线偏差 `数字\r\n`；接收通过 `wireless_uart_read_buffer()` 读取 |
| UART7 | PB15 TX / PB16 RX | 保留原陀螺仪协议，采集 yaw 和 Z 轴角速度 |
| UART4 | PB21 TX / PB22 RX | 通用接口，默认不发送；旧 `B2 2B + 任务号 + 左右轮速` 帧及 task 模块已删除 |

UART4 可使用 `UART_TryReadByte(UART_PORT_4, ...)` 和 `UART_TryWriteByte(UART_PORT_4, ...)`；需要中断接收时，先注册 `UART_SetRxCallback()`，再调用 `UART_EnableRxInterrupt()`。回调在中断中执行，不应在其中绘图或启停底盘。UART4 的中断转发已经接好。

无线默认遥测使用 `wireless_uart_try_send_buffer()`，模块忙时保留剩余字节，下一次循环继续。原阻塞发送接口仍可用，但会影响主循环巡线时序。陀螺仪未新增掉线超时机制，屏幕上的角度为最后收到的数值。

## 构建与导入

现有工具链：TI Arm Clang 4.0.3.LTS、MSPM0 SDK 2.11.00.07、SysConfig 1.28.0。没有安装或切换工具链。

从新项目根目录运行 PowerShell 7：

```powershell
Set-Location 'F:\Projects\MedicineCar'
& '.\ChassisPlatform\tools\Build.ps1'
```

脚本支持 `-CompilerRoot`、`-SdkRoot`、`-SysConfigRoot` 覆盖工具安装目录。构建产物在 `ChassisPlatform\build`，日志为 `build.log`，可加载固件为 `MedicineCar_ChassisPlatform.out`。子进程 TEMP/TMP/TMPDIR 指向 `F:\Projects\MedicineCar\.tmp`。脚本不烧录。

CCS 使用“导入已有 CCS 工程”，选择本目录；工程名为 `MedicineCar_ChassisPlatform`。CCS 工作区和 Debug 输出也必须留在 `F:\Projects\MedicineCar` 内。`build`、`tests`、`tools` 已从 CCS 源码扫描中排除，避免重复编译命令行生成文件。SDK 启动文件通过 SysConfig/SDK 引用，工程不引用历史目录。

项目使用本地 `platform_linker.cmd`，将栈设置为 2 KiB，并使用 ROM 初始化模式。SysConfig 因关闭自动链接脚本生成，会提示一条设备迁移警告，这是预期提示；更换芯片时须同步审查此链接脚本。CCS 界面导入构建尚未实际执行，已验证的是命令行完整构建。

## 验收范围

`tools/verify_firmware.py` 使用 Python 标准库检查已链接固件的 ARM 格式、复位向量、2 KiB 栈、ROM 初始化、六个应用中断向量及旧任务符号是否移除：

```powershell
python '.\ChassisPlatform\tools\verify_firmware.py'
```

当前已完成 SysConfig 校验、完整编译链接和固件结构检查。没有连接开发板运行、烧录或验证实际电机方向、灰度标定、巡线稳定性、屏幕时序及串口链路。

上板验收依次检查：上电停机；SW2 启动及 Ramp；SW3 和程序停止立即清零输出；重启重新爬升；经过终点时 END 改变且继续巡线；上层主动停止；无线忙时巡线继续；UART4 不再输出旧帧；屏幕字段与测量一致。首次验收可先架空车轮。保留的标定、PID 和电机方向来自原 P20，硬件接线变化时需要重新确认。

`tools/gray16_calibrate.py` 是原有离线标定辅助工具。当前默认无线输出是位置值，不是 16 路原始 ADC 日志；使用标定工具前应另行采集对应格式的数据。
