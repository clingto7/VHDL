-- ============================================================================
-- tone_gen : 无源蜂鸣器音调发生器
--
-- 原理：无源蜂鸣器需要外部供给音频方波；板上 BEEP（P13）经 1K 电阻驱动
--   NPN 三极管（高电平导通发声）。输出 50% 占空比方波：计数器数到
--   半周期 N 翻转一次输出，频率 = CLK_FREQ_HZ / (2*N)。
--
-- 音符表（C 大调，编号 1..16，0 = 静音），频率以厘赫兹（0.01Hz）整数化；
--   半周期表在 elaboration 期由函数折算成常数 ROM（无运行期除法）：
--     N(note) = CLK_FREQ_HZ * 100 / (2 * FREQ_CHZ(note))
--   板级 12MHz 下各音相对标准频率误差 < 0.1%。
--
-- sound_en = '0' 或 note = 0 时输出恒 '0'（静音）。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tone_gen is
	generic (
		CLK_FREQ_HZ : integer := 12_000_000
	);
	port (
		clk      : in  std_logic;
		note     : in  integer range 0 to 16;	-- 0 = 静音
		sound_en : in  std_logic;
		beep     : out std_logic
	);
end entity tone_gen;

architecture rtl of tone_gen is

	-- 音符频率，单位厘赫兹（0.01Hz）；下标 0 = 静音占位
	type freq_table_t is array (0 to 16) of integer;
	constant FREQ_CHZ : freq_table_t := (
		 0,		-- 静音
		 26163,	-- 1  C4
		 29366,	-- 2  D4
		 32963,	-- 3  E4
		 34923,	-- 4  F4
		 39200,	-- 5  G4
		 44000,	-- 6  A4
		 49388,	-- 7  B4
		 52325,	-- 8  C5
		 58733,	-- 9  D5
		 65926,	-- 10 E5
		 69846,	-- 11 F5
		 78399,	-- 12 G5
		 88000,	-- 13 A5
		 98777,	-- 14 B5
		104650,	-- 15 C6
		117466	-- 16 D6
	);

	-- 半周期：N = CLK*100 / (2*f)，取整；频率误差 < N/(2*CLK*N) << 0.1%
	function half_period(note : integer) return integer is
		variable n : integer;
	begin
		if note = 0 or FREQ_CHZ(note) = 0 then
			return 1;
		end if;
		n := (CLK_FREQ_HZ * 100) / (2 * FREQ_CHZ(note));
		if n < 1 then
			return 1;
		end if;
		return n;
	end function half_period;

	-- 半周期常数 ROM（elaboration 期折叠，随 generic 缩放，TB 可用小 CLK）
	function make_half_table return freq_table_t is
		variable t : freq_table_t;
	begin
		for i in 0 to 16 loop
			t(i) := half_period(i);
		end loop;
		return t;
	end function make_half_table;

	constant N_HALF  : freq_table_t := make_half_table;
	constant N_MAX   : integer := half_period(1);	-- 最低音 C4 半周期最长

	signal n_sel   : integer range 0 to N_MAX := 1;
	signal n_cnt   : integer range 0 to N_MAX - 1 := 0;
	signal toggle_q : std_logic := '0';

begin

	n_sel <= N_HALF(note);

	tone_proc : process (clk)
	begin
		if rising_edge(clk) then
			if sound_en = '0' or note = 0 then
				n_cnt    <= 0;
				toggle_q <= '0';
			elsif n_cnt >= n_sel - 1 then
				n_cnt    <= 0;
				toggle_q <= not toggle_q;
			else
				n_cnt <= n_cnt + 1;
			end if;
		end if;
	end process tone_proc;

	beep <= toggle_q;

end architecture rtl;
