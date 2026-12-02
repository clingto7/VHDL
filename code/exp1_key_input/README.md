# 实验一 矩阵按键 + 数码管键入系统

作者：组员（iyyy09），代码评审与流程适配：组长。
状态：nvc 仿真全过（功能模式 + 12MHz 板级时序模式）；Diamond 综合 0 latch；
板上验收：**待接板**（bit 已产出，插板后 `tools/dev.sh flash exp1` 即可）。

## 功能

| 输入 | 核心板数码管显示 |
| --- | --- |
| 上电 | `--` |
| 核心板 KEY1 至 KEY4 | `-1` 至 `-4` |
| 底板矩阵 K1 至 K16 | `01` 至 `16` |

松开按键保留最后一次显示（即检查表"按下更新、其他时候保持"的语义）。
长按只产生一次事件；同时检测到多个矩阵键保持原显示；独立键与矩阵键同时
确认时独立键优先。

矩阵键号：ROW1(N8) 对应 K1-K4，ROW2(P8) 对应 K5-K8，ROW3(N7) 对应 K9-K12，
ROW4(P7) 对应 K13-K16；每行四个键依次对应 COL1-4（L3/N5/P6/N6，1K 上拉）。
行序与列序均经探针板上实测（见 exp5 DESIGN.md 第 7 节）。

## 结构

- `src/lab1_keypad.vhd`：顶层。**按列扫描**（检测现场修改演示项：原按行版本
  见 git 历史，两种方向下键位编号与显示完全一致）——列线轮转拉低（每列 1ms，
  整轮 4ms，活动列低、其余列驱动高电平），两拍同步后采样行线，键图跨步写回
  保持 K1..K16 行优先编号；多键歧义保持上次键值。
- 行线读取侧开 FPGA 内部弱上拉（V2.2 底板仅列线有 1K 外部上拉，行线无）。
- `src/key_debounce.vhd`：参数化宽度/窗口的稳定性滤波器，10 个扫描帧
  （约 40ms）一致才确认状态变化。
- `sim/tb_lab1_keypad.vhd`：自检式 testbench，双模式
  （默认功能加速模式；`-gBOARD_TIMING=true` 为 12MHz 实际时序模式），
  覆盖全部 20 键、扫描顺序、触点抖动、松键保持、长按与多键。
- `constraints/lab1_keypad.lpf`：引脚约束（行线开 FPGA 内部弱上拉，
  列线为推挽输出）。

显示字形表（`CORE_LABELS`/`MATRIX_LABELS`）即检测"现场修改显示"的抓手：
改表内字符即可，译码支持 0-9、A/b/C/d/E/F、横杠、小数点、空格。

## 验证与流程

```sh
cd ~/ws/VHDL
tools/dev.sh sim exp1     # nvc 功能模式自检
# 板级时序模式: nvc -a src/*.vhd sim/tb_lab1_keypad.vhd \
#   -e tb_lab1_keypad -gBOARD_TIMING=true -r
tools/dev.sh synth exp1   # Docker 内 Diamond, 0 latch, 19519 字节 bit
tools/dev.sh flash exp1   # JTAG 写 SRAM（掉电即失）
```

ModelSim/Questa 亦可：`do sim/run.do`（`do sim/run.do true` 为板级时序模式）。
历史结果：Questa 两模式全过；nvc 两模式全过；Diamond LSE 综合 0 latch，
19519 字节 bit（板上现象待接板确认）。

## 上板验收清单（接板后）

1. 上电显示 `--`
2. 核心板 KEY1-KEY4 → `-1`..`-4`，松开保持
3. 底板 K1-K16 → `01`..`16`（左管十位、右管个位），松开保持
4. 长按只更新一次；两键同按保持原显示；独立键优先于矩阵键
5. 现场修改演示：改 `MATRIX_LABELS` 首项（如 `"01"` → `"A1"`）重新综合烧录
