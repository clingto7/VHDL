# 硬件描述语言与系统仿真 · 学期实验 (2026 Fall)

硬件平台：STEP-MXO2 V2（小脚丫，Lattice LCMXO2-4000HC-4MG132C）+ STEP-Baseboard 底板
开发工具：本组 Mac 端用 nvc 仿真 + Docker 内 Lattice Diamond 3.14 综合；
组内 Windows 同学直接用 Windows 版 Diamond（同一 LSE 综合引擎）。
全部代码 **VHDL**（课程要求：非 VHDL 得 0 分），已过 `--std=1993` 严格分析。

## 本组实验安排

| # | 实验 | 类别 | 分值 | 状态 |
|---|---|---|---|---|
| 一 | 矩阵按键+数码管键入系统 | 基础必做 | 5 | 仿真过，待接板验收 |
| 二 | PWM 呼吸灯 | 限选（本组选做 1） | 5 | 完成，已上板验收 |
| 三 | 交通灯（FSM + 行人相位） | 限选（本组选做 2） | 5 | 完成，已上板验收 |
| 五 | 电子琴（16 键矩阵 + 小星星播放） | 五选一（本组选做） | 10 | 完成，已上板验收 |

每个实验目录含：`src/` 源码、`sim/` 自检式 testbench、`constraints/` 引脚约束、
`DESIGN.md` 设计决策与板级实测记录（含检测现场修改预案表，见各文件第 8 节）。

## 目录结构

```
code/
├── exp1_key_input/          实验一
├── exp2_pwm_breathing_led/  实验二 PWM 呼吸灯（仿真 37 项全过）
├── exp3_traffic_light/      实验三 交通灯（仿真 56 项全过）
└── exp5_piano/              实验五 电子琴（仿真 164 项全过）
tools/
├── dev.sh                   Mac 端统一入口: sim / synth / flash / status
└── docker-diamond/          Docker 内 Diamond 3.14 综合环境与工程文件
```

## Windows + Diamond 使用指南

### 0. 准备

1. 安装 Lattice Diamond（官网下载 Windows 版）。
2. 官网申请免费 Node-locked license（绑定自己电脑的 MAC），放到 Diamond 的 license 目录。
3. 获取源码：`git clone https://github.com/clingto7/VHDL.git`，或直接下载仓库 zip。
   综合只需要每个实验的 `src/*.vhd` 和 `constraints/*.lpf`，其余文档不影响。

### 1. 建工程（以实验三为例，其余同）

1. File → New → Project：工程名任意（建议 exp3），路径**不要含中文或空格**。
2. 器件选择：**LCMXO2-4000HC-4MG132C**，综合工具 LSE（默认）。
3. 加入源码：`exp3_traffic_light/src/` 下 4 个 `.vhd` 全部加入。
4. 加入约束：`exp3_traffic_light/constraints/traffic_light.lpf`。
5. 设置顶层：在 `traffic_light_top.vhd` 上右键 Set as Top-Level Entity。

三个实验的顶层与板级外设：

| 实验 | 顶层实体 | 板上用到的资源 |
|---|---|---|
| exp2 | `breathing_led_top` | LED8 (P9)、Key1/3/4、双数码管 |
| exp3 | `traffic_light_top` | 两颗三色 LED、双数码管、SW1/SW2、Key3(Reset)、Key1(行人) |
| exp5 | `piano_top` | 底板矩阵键盘 K1-K16、底板蜂鸣器、双数码管、SW1/SW2、8 个 LED |

### 2. 综合与烧录

1. Process 面板双击 **Run Synthesis**（LSE）——应 0 error；warning 见各实验 DESIGN.md 的已知清单。
2. 通过后双击 **Export Bitgen**，得到 `.bit` 文件。
3. File → **Programmer** → 检测到小脚丫（FT232H）→ 加入 `.bit` → 编入 **SRAM**。
   注意：SRAM 掉电即失，重新上电要重新烧录，这是正常现象；写内部 flash 需另出 `.jed`。
4. 也可以直接使用本仓库 Release/`out` 里已有的 `.bit`（综合产物平台无关），跳过 1-2 步先看现象。

### 3. 板上现象速查

- **exp2**：上电即呼吸（1s 周期）；Key1 循环 0.5/1/1.5/2s；Key4 循环 100/75/50/25% 亮度；
  Key3 复位；数码管左管速度档/右管亮度档，复位显示 `--`，DP2 心跳。
- **exp3**：SW2=ON 非对等（左管 8..1/右管 4..1）；只拨 SW1 黄闪（1Hz，显示 `--`）；
  Key1 行人请求（循环末尾双向红 3s）；Key3 复位；DP = 拨码原码。详见 exp3 DESIGN.md。
- **exp5**：默认弹奏——K1..K16 = C4..D6（行优先），按住发声；SW1=ON 循环播放小星星
  （SW2=ON 加速一倍）；数码管显示音符编号 01..16；LED1-8 音高流水。详见 exp5 DESIGN.md。

### 4. 注意事项

- **中文注释编码**：源码是 UTF-8，Windows 的 Diamond 编辑器可能显示乱码——
  **不影响综合**（LSE 有 UTF-8 注释编译通过的先例）。介意显示可转 GBK 副本：
  `iconv -f UTF-8 -t GBK 输入 -o 输出`（或任意转码工具）。
- **exp5 键盘映射按 V2.2 底板实测**（驱动行 N8/P8/N7/P7、读列 L3/N5/P6/N6，
  见 exp5 DESIGN.md 第 7 节探针实测）。若你的底板是老版 V2.1 且按键音不对
  （现象是"音错"而不是"无声"），交换 `piano.lpf` 里 row[1..4] 的引脚顺序即可。
- exp5 需要小脚丫**插在底板上**（矩阵键盘与蜂鸣器在底板）；exp2/exp3 仅需核心板。
- exp5 同一行两个键同时按下属于矩阵键盘硬件竞争，无定义行为，演示时避免。

### 5. 修改代码后的验证

改完 VHDL 重新 Run Synthesis → Export → Programmer 即可。建议同时跑一遍仿真
testbench（`sim/` 下，自检式，任何支持 VHDL-93 的仿真器可跑），例如 ModelSim：

```tcl
vlib work
vcom src/*.vhd sim/tb_*.vhd
vsim tb_xxx -do "run -all"
```

输出 `PASS:`/`FAIL:` 计数，全 PASS 为过。各实验预期：exp2 37 项、exp3 56 项、exp5 164 项。

## Mac / Docker 流程（本组组内参考）

Mac 不装 Diamond，用 Docker 内 Linux 版 Diamond 3.14 + nvc 仿真 + openFPGALoader 烧录，
统一入口：

```sh
cd ~/ws/VHDL
tools/dev.sh sim exp3      # nvc 仿真自检
tools/dev.sh synth exp3    # Docker 综合 -> tools/docker-diamond/out/exp3_impl1.bit
tools/dev.sh flash exp3    # openFPGALoader JTAG 写 SRAM
tools/dev.sh all exp3      # 三步连跑；status 查环境
```

环境搭建见 `tools/docker-diamond/README.md`。综合引擎同为 LSE，与 Windows 版结果功能等价。

## 关键要求备忘

- 检测时**随机抽 1 名组员**现场演示 + 按要求修改代码，每人都必须能独立讲解
- 检查评分记录表逐项：exp2 亮度可调；exp3 三色灯/数码管倒计时/**Reset 有效**；
  exp5 发音对应音调/播放乐谱/特色展示；各项均含"按要求现场修改"
- 现场修改预案见各实验 DESIGN.md 第 8 节（时长/频率/映射等均 generic/常数化，单点改动）
- 报告需含：方框图/状态图、关键代码说明、Testbench + 带注释仿真波形、FPGA 资源占用、
  相关 warning 解释、问题与解决
- 代码风格：tab 缩进、注释充分、状态机/计数器/分频器等标准单元可识别、无 latch
  （三个实验综合 latch 均为 0）
