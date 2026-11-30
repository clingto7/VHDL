# 生成实验二报告插图：图 2-1 系统方框图、图 2-2 呼吸斜坡状态转移图
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
from matplotlib import font_manager

CJK = "PingFang SC"
MONO = "Menlo"
plt.rcParams["font.family"] = ["Menlo", CJK]
plt.rcParams["axes.unicode_minus"] = False

OUT = "/Users/m1zu/ws/VHDL/code/exp2_pwm_breathing_led/docs"
import os
os.makedirs(OUT, exist_ok=True)

EDGE = "#333333"
FILL_ENGINE = "#E8EEF7"
FILL_DEBOUNCE = "#F2F2F2"
FILL_DISP = "#EAF3EA"
FILL_STATE = "#E8EEF7"

def box(ax, x, y, w, h, text, fill="#FFFFFF", fs=11, lw=1.2, mono=False):
    ax.add_patch(FancyBboxPatch((x, y), w, h,
        boxstyle="round,pad=0.02,rounding_size=0.06",
        edgecolor=EDGE, facecolor=fill, linewidth=lw))
    fam = None
    ax.text(x + w/2, y + h/2, text, ha="center", va="center", fontsize=fs,
            fontfamily=fam, color="#111111", linespacing=1.5)

def arrow(ax, x1, y1, x2, y2, text="", fs=9, style="-|>", ls="-", lw=1.3,
          toff=(0, 0.16), color=EDGE):
    ax.add_patch(FancyArrowPatch((x1, y1), (x2, y2), arrowstyle=style,
        mutation_scale=14, color=color, linewidth=lw, linestyle=ls,
        shrinkA=2, shrinkB=2))
    if text:
        ax.text((x1+x2)/2 + toff[0], (y1+y2)/2 + toff[1], text,
                ha="center", va="bottom", fontsize=fs, color="#111111")

# ============ 图 2-1 系统方框图 ============
fig, ax = plt.subplots(figsize=(9.2, 5.4), dpi=220)
ax.set_xlim(0, 100); ax.set_ylim(0, 58); ax.axis("off")

# 输入
box(ax, 1, 46, 12, 5, "Key1  L14", FILL_DEBOUNCE, 10, mono=True)
box(ax, 1, 38, 12, 5, "Key3  M14", FILL_DEBOUNCE, 10, mono=True)
box(ax, 1, 30, 12, 5, "Key4  N14", FILL_DEBOUNCE, 10, mono=True)
box(ax, 1, 20, 12, 5, "12MHz\n晶振 C1", FILL_DEBOUNCE, 10)

# 消抖
box(ax, 19, 42, 16, 5.5, "key_debounce\n（40ms 消抖＋按下沿）", FILL_DEBOUNCE, 9.5)
box(ax, 19, 30, 16, 5.5, "key_debounce\n（Key3 消抖→复位电平）", FILL_DEBOUNCE, 9.5)

# 引擎
box(ax, 43, 27, 30, 24, "", FILL_ENGINE)
ax.text(58, 48.2, "breath_engine", ha="center", fontsize=12,
        fontfamily=MONO, weight="bold", color="#1a3a6b")
ax.text(58, 44.6, "三角波斜坡  ramp 0..12000", ha="center", fontsize=9.5)
ax.text(58, 41.4, "STEP = 250×(speed_idx+1) 时钟", ha="center", fontsize=9.5)
ax.text(58, 38.2, "duty = ramp×(4−bright_idx)/4", ha="center", fontsize=9.5)
ax.text(58, 35.0, "PWM：pwm_cnt 0..11999 循环", ha="center", fontsize=9.5)
ax.text(58, 31.8, "pwm_out = pwm_cnt < duty", ha="center", fontsize=9.5)
ax.text(58, 28.6, "档位：speed_idx / bright_idx", ha="center", fontsize=9.5)

# 输出
box(ax, 82, 40, 15, 6, "非门（低有效）\nLED8  P9", "#FDF2F2", 9.5)
box(ax, 82, 22, 15, 10, "mode_display\n段码译码\n＋复位 -- ＋心跳", FILL_DISP, 9.5)
box(ax, 82, 8, 15, 7, "双七段数码管\nDIG1(C9) DIG2(A12)", "#FDF2F2", 9.5)

# 连线：按键→消抖
arrow(ax, 13.2, 48.5, 18.8, 46.5)
arrow(ax, 13.2, 33, 18.8, 33)
arrow(ax, 13.2, 40.5, 43, 24.5)  # Key4 直入引擎（脉冲）
arrow(ax, 13.2, 22.5, 42.8, 28.5)  # 时钟
# 消抖→引擎
arrow(ax, 35.2, 44.5, 42.8, 46.5, "key1_pressed", 8.5, toff=(-1.5, 0.55))
arrow(ax, 35.2, 32.5, 42.8, 30.5, "rst_n（低有效）", 8.5, toff=(5.5, 0.3))
# 引擎→LED
arrow(ax, 73.2, 44, 81.8, 43, "pwm_out", 8.5, toff=(0, 0.1))
# 引擎→显示
arrow(ax, 73.2, 29, 81.8, 28, "档位/方向", 8.5, toff=(0, 0.1))
# 显示→数码管
arrow(ax, 89.5, 21.8, 89.5, 15.2)
# LED 反相标注
ax.text(77.4, 47.3, "取反", fontsize=8.5, color="#555555")

ax.text(50, 3.5, "板卡：STEP-MXO2 V2（LCMXO2-4000HC）　时钟：12MHz　消抖：40ms",
        ha="center", fontsize=9, color="#555555")
fig.tight_layout(pad=0.4)
fig.savefig(f"{OUT}/fig2-1_block.png", bbox_inches="tight", facecolor="white")
plt.close(fig)

# ============ 图 2-2 呼吸斜坡状态转移图 ============
fig, ax = plt.subplots(figsize=(8.6, 4.2), dpi=220)
ax.set_xlim(0, 100); ax.set_ylim(0, 46); ax.axis("off")

box(ax, 8, 16, 30, 14, "", FILL_STATE)
ax.text(23, 24.5, "变亮段", ha="center", fontsize=13, fontfamily=CJK, weight="bold")
ax.text(23, 20.2, "ramp_up = 1", ha="center", fontsize=10.5)
ax.text(23, 17.4, "每 STEP 个时钟：ramp + 1", ha="center", fontsize=9.5)

box(ax, 62, 16, 30, 14, "", FILL_STATE)
ax.text(77, 24.5, "变暗段", ha="center", fontsize=13, fontfamily=CJK, weight="bold")
ax.text(77, 20.2, "ramp_up = 0", ha="center", fontsize=10.5)
ax.text(77, 17.4, "每 STEP 个时钟：ramp − 1", ha="center", fontsize=9.5)

# 转移：变亮→变暗（到达上限）
arrow(ax, 38.4, 26, 61.6, 26, "", lw=1.6)
ax.text(50, 27.2, "ramp = 12000（亮度上限）", ha="center", fontsize=9.5)
# 转移：变暗→变亮（到达 0）
arrow(ax, 61.6, 19, 38.4, 19, "", lw=1.6)
ax.text(50, 15.6, "ramp = 0（全灭）", ha="center", fontsize=9.5)

# 自环（简化表示：用弧线）
from matplotlib.patches import Arc
ax.add_patch(Arc((23, 31.5), 16, 7, theta1=15, theta2=165, color=EDGE, lw=1.3))
ax.annotate("", xy=(16.5, 30.9), xytext=(29.5, 30.9),
            arrowprops=dict(arrowstyle="-|>", color=EDGE, lw=1.3))
ax.text(23, 36.6, "每 STEP 时钟：duty 未到上限时 ramp + 1", ha="center",
        fontsize=9, color="#444444")

ax.add_patch(Arc((77, 31.5), 16, 7, theta1=15, theta2=165, color=EDGE, lw=1.3))
ax.annotate("", xy=(70.5, 30.9), xytext=(83.5, 30.9),
            arrowprops=dict(arrowstyle="-|>", color=EDGE, lw=1.3))
ax.text(77, 36.6, "每 STEP 时钟：ramp 未到 0 时 ramp − 1", ha="center",
        fontsize=9, color="#444444")

# 参数注释
ax.text(50, 8.5, "STEP = STEP_BASE_CLKS × (speed_idx + 1)　← 决定呼吸周期（Key1 四档）",
        ha="center", fontsize=10, color="#1a3a6b")
ax.text(50, 5.0, "duty = ramp × (BRIGHT_LEVELS − bright_idx) ÷ BRIGHT_LEVELS　← 决定峰值亮度（Key4 四档）",
        ha="center", fontsize=10, color="#1a3a6b")
ax.text(50, 1.8, "复位（rst_n=0）：ramp=0、ramp_up=1、档位回默认", ha="center",
        fontsize=9.5, color="#555555")

fig.tight_layout(pad=0.4)
fig.savefig(f"{OUT}/fig2-2_fsm.png", bbox_inches="tight", facecolor="white")
plt.close(fig)
print("figures written to", OUT)
