# tools/docker-diamond - Mac 上用 Diamond 无头综合并烧写 MachXO2 工程

目标：在 Mac 上完成 exp2 的综合、布局布线、生成比特流，再由宿主机 `openFPGALoader` 经 JTAG 烧进核心板。
综合用的是课程同一套 Diamond 工具链，报告需要的资源占用和 warning 也从这里取。

## 已验证

2026-11-25（综合链路）：

- Apple Silicon 上 amd64 容器可运行（Rosetta，Docker Desktop）。
- 镜像 `diamond-mxo2` 由安装器的 7z 分段直接组装，目录树齐全。
- 官方安装器是 Qt IFW 图形程序（不是 BitRock，`--mode` 不存在），无界面模式下
  xcb 平台浮点异常崩溃、minimal 平台挂死，所以改用 `carve.py` 解剖出分段再解包。
- `diamondc` 在容器内可用；license 到位后 Synthesis、Map、PAR、Bitgen 全部跑通。

2026-11-29（烧录链路）：

- 板子的 FT232H 在 Mac 上枚举为 `0403:6014 Single RS232-HS`。
- `openfpgaloader -b step-mxo2_v2 --detect` 读到 `idcode 0x12bc043`，
  `MachXO2 LCMXO2-4000HC/LCMXO2-2000UHC`。
- `openfpgaloader -b step-mxo2_v2 out/exp2_impl1.bit` 写 SRAM 成功，退出码 0。
- 不需要 root，也不需要停掉或卸载 macOS 自带的 FTDI 驱动。

## 一次性准备

1. **安装包**（已完成）：`installer/3.14.0.75.2_Diamond_lin.run`（2.1GB）。
   `carve.py` 把它解剖成 7z 分段（`installer/carved/`），Dockerfile 跳过
   questasim 和 micosystem 两段，其余直接解包组装。
2. **license**（已完成）：Lattice Licensing Portal 里注册 `Diamond-Base-NL`
   （免费的 Node-Locked 基础版，激活后有效期到 2126 年），再到 List Licenses 里激活，
   host 类型选 ETHERNET，Host ID 填 `000C29D5148E`（不带冒号）。
   激活后 Fulfillment Details 页的文本框里就是 license 全文，存为 `license/license.dat`。
   门户拒绝过两个 Host ID：本地管理地址 `02:50:F2:00:00:42` 和本机 Wi-Fi 网卡的 MAC。
   `000C29D5148E` 被接受，容器的 `--mac-address` 与它一致。

## 日常使用

```sh
cd tools/docker-diamond
./run-synth.sh     # 综合、布局布线、比特流，产物在 out/
./flash-mac.sh     # 经 JTAG 写入 SRAM（也可带一个 .bit 路径作参数）
```

`out/` 里主要有 `exp2_impl1.bit`（比特流）、`exp2_impl1.mrp`（资源占用）、
`synthesis.log`（综合日志，含 warning 和时序估计）。`.jed` 文件目前还没有产出，
所以只能写 SRAM，掉电后设计丢失；要固化到内部 flash 还需要解决 `.jed` 的导出。

## 烧录注意

- 线要插在**核心板**的 micro-USB 口。底板左下角还有一个 UART 口（CP2102），
  那个口不能下载，插上去 Mac 只会看到一个串口设备。
- 线必须是能传数据的，纯充电线只会让板子亮灯，Mac 上看不到设备。
- 板卡定义 `step-mxo2_v2` 自带线型 `ft232`。openFPGALoader 的线型名里没有 `ft232H`，
  写错会报 `error : ft232H not found`，这条报错的意思是线型名不存在，不是设备没找到。

## 结构

```
Dockerfile       rockylinux:8 + carved 7z 分段组装（跳过 questasim/micosystem）
build.sh         容器内入口：跑 build.tcl，把 .bit/.ncd/.mrp/日志收到 /work/out
build.tcl        prj_project open -> Synthesis/Map/PAR/Export(Bitgen) -> close
exp2.ldf         手写 Diamond 工程文件，顶层 breathing_led_top，器件 LCMXO2-4000HC-4MG132C
Strategy1.sty    策略文件（参照往届工程的 .sty），ldf 里引用了它
carve.py         从官方 .run 安装器解剖 7z 分段
installer/       官方 .run 与 carved/ 分段（不入库）
run-synth.sh     宿主侧包装：挂载源码、约束、license、输出目录，固定容器 MAC
build-image.sh   宿主侧镜像构建
flash-mac.sh     宿主侧烧录：先检测再写 SRAM，输出追加到 out/flash.log
license/         license.dat（不入库）
out/             综合产物和烧录日志（不入库）
```

## 未解决与未验证

- `.jed` 导出：单独调用 `bitgen` 只出 `.bit`；`Strategy1.sty` 里把
  `PROP_BIT_OutFormatBitGen` 改成了 `JEDEC File`，但没有生效。写 flash 之前需要解决。
- 时序：`.lpf` 里没有频率约束，日志里的“所有约束满足”是按默认 1 MHz 目标得出的。
  综合阶段估计的可达频率约 54 MHz（`synthesis.log` 末尾的表），布局布线后的时序报告
  没有查看。12 MHz 下预计没有问题，但报告里引用时要说明这一点。
- 综合日志里有重复寄存器合并的提示（`u_display` 的段寄存器之间，工具判定输入相同后合并），
  写报告时需要解释。
