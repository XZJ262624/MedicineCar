# 底盘拆分记录 — 2026-10-16

用户确认采用自动巡线、保留 Ramp、持续巡线、终点检测只提供状态的方案后，在 `F:\Projects\MedicineCar\ChassisPlatform` 创建独立 CCS 工程。源代码参考为 `F:\CCS_project\P20_M0G3519_Ramp`。

删除旧任务选择、确认、任务流程、任务完成停车以及 UART4 任务号/轮速协议。保留灰度采集与巡线、编码器速度闭环、Ramp、UART1 无线、UART7 陀螺仪、UART4 通用串口；重写 IPS200 底盘状态界面和按键/程序启停入口，蜂鸣器仅提示状态变化。具体行为、接口、构建与上板步骤见 [底盘工程说明](../ChassisPlatform/README.md)。

验证结果：

- SysConfig 校验及 TI Arm Clang 4.0.3.LTS 完整编译链接通过。唯一 SysConfig 警告来自关闭自动链接脚本生成；项目自有链接脚本设置 2 KiB 栈。编译日志在 `ChassisPlatform/build/build.log`。
- 固件结构检查通过：ARM ELF、复位向量、2 KiB 栈、ROM 初始化、六个应用中断向量有效；没有旧 task 符号。结果在 `ChassisPlatform/build/verification.json`。
- 项目 XML 可解析，源码和构建配置未发现历史目录回写路径。新项目输出路径检查通过。
- 未连接硬件、烧录或执行实车运行测试；CCS 界面导入构建尚未验证。

历史备份与源码复核通过：11,148 个文件、362 个附加数据流，`ArchiveVerified=true`、`HistoryUnchanged=true`、差异为空。验收记录为 [verification-20261016-025900-5e4fce92.json](../backups/ccs-history-20261016-085808-2aefe79b/verification-20261016-025900-5e4fce92.json)。

当前会话仍没有强制只读隔离，`ReadOnlyHandleProbesPass=false`。本次依据用户已放宽的隔离要求进行新目录开发，通过只读访问与完整性核验保护历史参考；没有调整 Windows 权限，也没有向历史目录写入。

## 结构收简

按用户后续要求，删除新增的 Application/Platform.c/.h、Chassis.c/.h 和 Chassis_Config.h。保留原有功能模块；main.c 直接完成初始化与循环调度，显示直接读取各模块数据，启停使用 Gray_Track_SetEnabled(bool)。没有新增替代管理层，工程目录、CCS 工程名称和硬件配置保持不变。保留自动巡线、Ramp、终点状态、按键及程序启停、三路串口和状态显示。