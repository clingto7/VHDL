-- ============================================================================
-- seg_display : 实验三双数码管倒计时译码
--
-- 功能（核心板双 7 段数码管，极性与 exp2 实测一致）：
--   左管（DIG1 = C9）显示方向 A（主干道/灯1）剩余秒数
--   右管（DIG2 = A12）显示方向 B（次干道/灯2）剩余秒数
--   dash = '1' 时两管显示 '--'（黄闪、Reset 按住期间）
--   DP1/DP2 恒显示拨码原码（模式指示，独立于段码内容）
--
-- 极性（依据 STEP-MXO2 V2.1 原理图 + exp2 上板实测）：
--   段选 a..g 高有效（'1' 点亮）；位选 DIG 低有效，两位段线独立、恒选通。
--   段码表 0..9；数值 >= 10 时显示全灭（单管只能显示一位，DESIGN.md 第 4 节）。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity seg_display is
	port (
		clk       : in  std_logic;	-- 仅用于译码输出打一拍，防毛刺直上引脚
		val_a     : in  integer range 0 to 15;	-- 方向 A 剩余秒数
		val_b     : in  integer range 0 to 15;	-- 方向 B 剩余秒数
		dash      : in  std_logic;	-- '1' = 两管显示 '--'
		mode_bit1 : in  std_logic;	-- DP1 = sw1 同步值
		mode_bit2 : in  std_logic;	-- DP2 = sw2 同步值
		seg1      : out std_logic_vector(0 to 6);	-- 左管 a..g，高有效
		seg2      : out std_logic_vector(0 to 6);	-- 右管 a..g，高有效
		dp1       : out std_logic;
		dp2       : out std_logic;
		dig1      : out std_logic;	-- 位选，低有效，恒选通
		dig2      : out std_logic
	);
end entity seg_display;

architecture rtl of seg_display is

	type seg_table_t is array (0 to 9) of std_logic_vector(0 to 6);
	-- 下标 0..6 = 段 a..g，对应约束 seg[0]..seg[6] -> SEG-A..SEG-G
	constant SEG7 : seg_table_t := (
		"1111110",	-- 0
		"0110000",	-- 1
		"1101101",	-- 2
		"1111001",	-- 3
		"0110011",	-- 4
		"1011011",	-- 5
		"1011111",	-- 6
		"1110000",	-- 7
		"1111111",	-- 8
		"1111011"	-- 9
	);
	constant SEG_DASH  : std_logic_vector(0 to 6) := "0000001";	-- 只有 g 段
	constant SEG_BLANK : std_logic_vector(0 to 6) := "0000000";	-- 全灭（>=10）

	signal seg1_r : std_logic_vector(0 to 6);
	signal seg2_r : std_logic_vector(0 to 6);

begin

	decode_proc : process (clk)
	begin
		if rising_edge(clk) then
			if dash = '1' then
				seg1_r <= SEG_DASH;
				seg2_r <= SEG_DASH;
			else
				if val_a <= 9 then
					seg1_r <= SEG7(val_a);
				else
					seg1_r <= SEG_BLANK;
				end if;
				if val_b <= 9 then
					seg2_r <= SEG7(val_b);
				else
					seg2_r <= SEG_BLANK;
				end if;
			end if;
		end if;
	end process decode_proc;

	seg1 <= seg1_r;
	seg2 <= seg2_r;
	dp1  <= mode_bit1;
	dp2  <= mode_bit2;
	dig1 <= '0';	-- 两位各自独立段线，恒选通，无需扫描
	dig2 <= '0';

end architecture rtl;
