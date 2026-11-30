-- 变异验证: BRIGHT_LEVELS=8 时档位 4..7 应显示 5..8（修复前越界回落显示 0）
library ieee;
use ieee.std_logic_1164.all;

entity tb_tier_display is
end entity tb_tier_display;

architecture sim of tb_tier_display is
	signal clk        : std_logic := '0';
	signal speed_tier : integer range 0 to 7 := 0;
	signal bright_tier: integer range 0 to 7 := 0;
	signal heart      : std_logic := '0';
	signal seg1, seg2 : std_logic_vector(0 to 6);
	signal dp1, dp2, dig1, dig2 : std_logic;
	signal sim_done   : boolean := false;

	type seg_table_t is array (1 to 8) of std_logic_vector(0 to 6);
	constant SEG_T : seg_table_t := (
		"0110000", "1101101", "1111001", "0110011",
		"1011011", "1011111", "1110000", "1111111"
	);	-- 数字 1..8
	constant SEG_ZERO : std_logic_vector(0 to 6) := "1111110";
begin
	uut : entity work.mode_display
		generic map (SPEED_LEVELS => 4, BRIGHT_LEVELS => 8)
		port map (
			clk => clk, rst_n => '1',
			speed_tier => speed_tier, bright_tier => bright_tier, heart => heart,
			seg1 => seg1, seg2 => seg2, dp1 => dp1, dp2 => dp2,
			dig1 => dig1, dig2 => dig2
		);
	clk_gen : process
	begin
		while not sim_done loop
			clk <= '0'; wait for 5 ns;
			clk <= '1'; wait for 5 ns;
		end loop;
		wait;
	end process;
	stim : process
		variable fails : integer := 0;
		procedure check(cond : boolean; msg : string) is
		begin
			if cond then
				report "PASS: " & msg;
			else
				report "FAIL: " & msg severity error;
				fails := fails + 1;
			end if;
		end procedure check;
	begin
		-- 亮度档 0..7: 8 档全部按 tier+1 显示（修复前 4..7 越界回落 "0"）
		for t in 0 to 7 loop
			bright_tier <= t;
			wait for 20 ns;
			check(seg2 = SEG_T(t + 1),
				"bright tier " & integer'image(t) & " displays digit " &
				integer'image(t + 1));
		end loop;
		-- 速度档守常速档数 4: tier 4..7 越界仍显示 "0"（规格行为）
		for t in 4 to 7 loop
			speed_tier <= t;
			wait for 20 ns;
			check(seg1 = SEG_ZERO, "speed tier " & integer'image(t) &
				" out-of-range falls back to 0");
		end loop;
		sim_done <= true;
		if fails = 0 then
			report "TB: ALL CHECKS PASSED";
		else
			report "TB: FAILED with " & integer'image(fails) severity failure;
		end if;
		wait;
	end process stim;
end architecture sim;
