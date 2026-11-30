-- ============================================================================
-- traffic_light_top : 实验三 基于数码管独立显示和三色灯的交通指示系统 顶层
--
-- 板级连接（STEP-MXO2 V2，见实验要求书管脚分配表 + 原理图核对）：
--   clk12m : C1  - 12MHz 晶振
--   key1   : L14 - 行人过街请求（独创性功能），按下 = '0'
--   key3   : M14 - Reset（评分记录表检查项），按下 = '0'
--   sw1    : M7  - 拨码 1，ON = '1'（信号侧 10K 下拉，公共侧 +3.3V）
--   sw2    : M8  - 拨码 2，ON = '1'
--   三色灯1（A/主干道方向）：R=M2 G=N2 B=P2，共阳，公共脚 +3.3V，输出 '0' 点亮
--   三色灯2（B/次干道方向）：R=M3 G=N3 B=P4，同上；红通道限流 4K7，绿蓝 470R
--
-- 行为摘要（完整决策记录见本目录 DESIGN.md）：
--   sw=00 对等：双向各 绿6+黄2=8s，两管倒数 8..1（含黄）
--   sw=01 非对等：A 主干道 绿6+黄2=8s，B 次干道 绿2+黄2=4s
--   sw=10 黄闪：双向黄 1Hz，数码管 '--'
--   sw=11：保持当前模式
--   Key1 行人请求：锁存后在循环边界插入双向红 3s（两管倒数 3..1）
--   Key3 复位：按住灯全灭 + 显示 '--'，松开按当前模式从起点满秒开始
--   DP1/DP2：拨码原码直显（模式指示）
--
-- 仿真加速：generic 可在 testbench 中缩小（板上综合使用默认值）。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity traffic_light_top is
	generic (
		CLK_FREQ_HZ    : integer := 12_000_000;	-- 板级默认：12MHz
		MAIN_G_S       : integer := 6;			-- 主干道绿灯秒数
		SEC_G_S        : integer := 2;			-- 次干道绿灯秒数
		YELLOW_S       : integer := 2;			-- 黄灯秒数
		PED_S          : integer := 3;			-- 行人相位秒数
		DEBOUNCE_MS    : integer := 40;			-- 按键消抖
		MODE_SETTLE_MS : integer := 1			-- 拨码稳定窗
	);
	port (
		clk12m : in  std_logic;
		key1   : in  std_logic;
		key3   : in  std_logic;
		sw1    : in  std_logic;
		sw2    : in  std_logic;
		rgb1_r : out std_logic;		-- 共阳低有效，顶层统一取反
		rgb1_g : out std_logic;
		rgb1_b : out std_logic;
		rgb2_r : out std_logic;
		rgb2_g : out std_logic;
		rgb2_b : out std_logic;
		seg1   : out std_logic_vector(0 to 6);	-- 左管段 a..g，高有效
		seg2   : out std_logic_vector(0 to 6);	-- 右管段 a..g，高有效
		dp1    : out std_logic;
		dp2    : out std_logic;
		dig1   : out std_logic;		-- 位选，低有效，恒选通
		dig2   : out std_logic
	);
end entity traffic_light_top;

architecture rtl of traffic_light_top is

	signal key_ped  : std_logic;	-- 行人请求单拍脉冲
	signal reset_n  : std_logic;	-- Key3 消抖电平，'0' = 复位按住
	signal l_a_r, l_a_g, l_a_y : std_logic;	-- 内部灯色，高有效
	signal l_b_r, l_b_g, l_b_y : std_logic;
	signal cnt_a, cnt_b   : integer range 0 to 15;
	signal disp_dash      : std_logic;
	signal mode1, mode2   : std_logic;

begin

	-- Key1 消抖：只取按下脉冲（行人请求）
	u_key_ped : entity work.key_debounce
		generic map (
			CLK_FREQ_HZ => CLK_FREQ_HZ,
			DEBOUNCE_MS => DEBOUNCE_MS
		)
		port map (
			clk         => clk12m,
			key_in      => key1,
			key_level   => open,
			key_pressed => key_ped
		);

	-- Key3 消抖：取电平作异步复位（评分记录表检查项）
	u_key_rst : entity work.key_debounce
		generic map (
			CLK_FREQ_HZ => CLK_FREQ_HZ,
			DEBOUNCE_MS => DEBOUNCE_MS
		)
		port map (
			clk         => clk12m,
			key_in      => key3,
			key_level   => reset_n,
			key_pressed => open
		);

	u_fsm : entity work.traffic_fsm
		generic map (
			CLK_FREQ_HZ    => CLK_FREQ_HZ,
			MAIN_G_S       => MAIN_G_S,
			SEC_G_S        => SEC_G_S,
			YELLOW_S       => YELLOW_S,
			PED_S          => PED_S,
			MODE_SETTLE_MS => MODE_SETTLE_MS
		)
		port map (
			clk     => clk12m,
			rst_n   => reset_n,
			sw1     => sw1,
			sw2     => sw2,
			key_ped => key_ped,
			a_r     => l_a_r,
			a_g     => l_a_g,
			a_y     => l_a_y,
			b_r     => l_b_r,
			b_g     => l_b_g,
			b_y     => l_b_y,
			cnt_a   => cnt_a,
			cnt_b   => cnt_b,
			dash    => disp_dash,
			dp1     => mode1,
			dp2     => mode2
		);

	u_disp : entity work.seg_display
		port map (
			clk       => clk12m,
			val_a     => cnt_a,
			val_b     => cnt_b,
			dash      => disp_dash,
			mode_bit1 => mode1,
			mode_bit2 => mode2,
			seg1      => seg1,
			seg2      => seg2,
			dp1       => dp1,
			dp2       => dp2,
			dig1      => dig1,
			dig2      => dig2
		);

	-- 板上三色灯共阳：FPGA 输出 '0' 点亮，内部高有效逻辑统一取反
	-- 黄色 = 红 + 绿两通道同亮；蓝通道本设计不用，恒熄灭
	rgb1_r <= not (l_a_r or l_a_y);
	rgb1_g <= not (l_a_g or l_a_y);
	rgb1_b <= '1';
	rgb2_r <= not (l_b_r or l_b_y);
	rgb2_g <= not (l_b_g or l_b_y);
	rgb2_b <= '1';

end architecture rtl;
