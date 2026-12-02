# 16 路灰度元素离线回放

本测试使用实际巡线与 PID 源码。模拟的 ADC 按 16 选 1 地址返回采样值，可控时钟驱动 `Gray_Track_Update()`，模拟电机记录左右轮的目标值。无效标定用例在归一化后注入故障，以便覆盖固定标定表在正常输入下无法触发的分支。

## 运行

在 Windows x64 上安装 64 位 Python 3.10 或更高版本，以及支持 C11 的 MSVC x64 工具链。在 Visual Studio 的 **x64 Native Tools Command Prompt** 中进入包含 `.project` 的 CCS 工程目录，运行：

```console
python -B tests/gray_elements/run.py
```

若从包含 `ChassisPlatform/` 的上级目录执行，请使用 `python -B ChassisPlatform/tests/gray_elements/run.py`。每次运行都会重新编译，并在当前目录的 `.tmp/` 中建立独立的输出目录。脚本只使用 Python 标准库，可在不连接开发板的情况下运行。

## 覆盖与验证记录

- 穷举 65,536 种 16 路命中组合，逐帧检查左、右命中数、元素分类、寻线状态及终点标志。
- 六组动态用例覆盖 699/700 强度边界、10 ms 更新周期、斜入岔路优先、单侧连续 3 帧确认、连续 3 帧普通线后重新计数、长时间停留、丢线、无效标定、启停和初始化。
- 2026-12-02 在 Windows x64、MSVC 14.44.35207、Python 3.12.14 上从源码编译回放，全部用例通过。实际红线反射强度和运动时的识别效果仍需实车验证。
