library ieee;
use ieee.std_logic_1164.all;

entity tb_lab1_keypad is
	generic (BOARD_TIMING : boolean := false);
end entity;

architecture test of tb_lab1_keypad is
	function scan_cycles(on_board : boolean) return positive is
	begin
		if on_board then
			return 12000;
		end if;
		return 8;
	end function;

	constant CLOCK_PERIOD : time := 83334 ps;
	constant ROW_CYCLES : positive := scan_cycles(BOARD_TIMING);
	constant FRAME_PERIOD : time := 4 * ROW_CYCLES * CLOCK_PERIOD;
	constant STABLE_TIME : time := 12 * FRAME_PERIOD;
	type segment_digits is array (0 to 9) of std_logic_vector(7 downto 0);
	constant DIGITS : segment_digits :=
		(x"3F", x"06", x"5B", x"4F", x"66", x"6D", x"7D", x"07", x"7F", x"6F");
	constant DASH : std_logic_vector(7 downto 0) := x"40";

	signal clk, finished : std_logic := '0';
	signal core_key_n : std_logic_vector(3 downto 0) := (others => '1');
	signal matrix_pressed : std_logic_vector(15 downto 0) := (others => '0');
	signal matrix_col, matrix_row : std_logic_vector(3 downto 0);
	signal digit_1, digit_2 : std_logic;
	signal seg_1, seg_2 : std_logic_vector(7 downto 0);
begin
	clk <= not clk after CLOCK_PERIOD / 2 when finished = '0' else '0';

	dut : entity work.lab1_keypad
		generic map (ROW_CYCLES => ROW_CYCLES)
		port map (
			clk_12m => clk,
			core_key_n => core_key_n,
			matrix_col => matrix_col,
			matrix_row => matrix_row,
			digit_1 => digit_1,
			digit_2 => digit_2,
			seg_1 => seg_1,
			seg_2 => seg_2
		);

	-- Model the switches as connections between rows and pulled-up columns.
	-- Low can propagate through several closed switches, including ghost paths.
	process (matrix_row, matrix_pressed)
		variable row_low, col_low : std_logic_vector(3 downto 0);
	begin
		row_low := (others => '0');
		col_low := (others => '0');
		for row in 0 to 3 loop
			if matrix_row(row) = '0' then
				row_low(row) := '1';
			end if;
		end loop;
		for pass in 1 to 4 loop
			for row in 0 to 3 loop
				for col in 0 to 3 loop
					if matrix_pressed(4 * row + col) = '1'
						and (row_low(row) = '1' or col_low(col) = '1') then
						row_low(row) := '1';
						col_low(col) := '1';
					end if;
				end loop;
			end loop;
		end loop;
		matrix_col <= not col_low;
	end process;

	process
		procedure expect_display(left_glyph, right_glyph : std_logic_vector; label_text : string) is
		begin
			assert digit_1 = '0' and digit_2 = '0'
				report "Both common cathodes must be low" severity failure;
			assert seg_1 = left_glyph and seg_2 = right_glyph
				report "Incorrect segment outputs for " & label_text severity failure;
		end procedure;
	begin
		wait for FRAME_PERIOD;
		expect_display(DASH, DASH, "startup --");

		if BOARD_TIMING then
			core_key_n(0) <= '0';
			wait for 39 ms;
			expect_display(DASH, DASH, "core key before 40 ms");
			wait for 6 ms;
			expect_display(DASH, DIGITS(1), "debounced core key");
			matrix_pressed(15) <= '1';
			wait for 39 ms;
			expect_display(DASH, DIGITS(1), "matrix key before 40 ms");
			wait for 10 ms;
			expect_display(DIGITS(1), DIGITS(6), "debounced matrix key");
			report "PASS: board timing and key detection" severity note;
		else
			for row in 0 to 3 loop
				for pin in 0 to 3 loop
					if pin = row then
						assert matrix_row(pin) = '0' report "Wrong active row" severity failure;
					else
						assert matrix_row(pin) = 'Z' report "Inactive row must float" severity failure;
					end if;
				end loop;
				wait for FRAME_PERIOD / 4;
			end loop;

			-- Simulate short closures on both inputs followed by another bounce.
			core_key_n(0) <= '0';
			matrix_pressed(0) <= '1';
			wait for 6 * FRAME_PERIOD;
			expect_display(DASH, DASH, "first contact bounce");
			core_key_n(0) <= '1';
			matrix_pressed(0) <= '0';
			wait for 2 * FRAME_PERIOD;
			core_key_n(0) <= '0';
			matrix_pressed(0) <= '1';
			wait for 6 * FRAME_PERIOD;
			expect_display(DASH, DASH, "second contact bounce");
			core_key_n(0) <= '1';
			matrix_pressed(0) <= '0';
			wait for STABLE_TIME;

			for key in 0 to 3 loop
				core_key_n(key) <= '0';
				wait for STABLE_TIME;
				expect_display(DASH, DIGITS(key + 1), "core KEY" & integer'image(key + 1));
				core_key_n(key) <= '1';
				wait for STABLE_TIME;
				expect_display(DASH, DIGITS(key + 1), "core release");
			end loop;

			for key in 1 to 16 loop
				matrix_pressed(key - 1) <= '1';
				wait for STABLE_TIME;
				expect_display(DIGITS(key / 10), DIGITS(key mod 10), "matrix K" & integer'image(key));
				matrix_pressed(key - 1) <= '0';
				wait for STABLE_TIME;
				expect_display(DIGITS(key / 10), DIGITS(key mod 10), "matrix release");
			end loop;

			matrix_pressed(0) <= '1';
			matrix_pressed(1) <= '1';
			matrix_pressed(4) <= '1';
			wait for STABLE_TIME;
			expect_display(DIGITS(1), DIGITS(6), "ambiguous matrix keys");
			matrix_pressed <= (others => '0');
			wait for STABLE_TIME;

			-- All three events qualify in the same scan frame. KEY1 wins.
			core_key_n(0) <= '0';
			core_key_n(1) <= '0';
			matrix_pressed(15) <= '1';
			wait for STABLE_TIME;
			expect_display(DASH, DIGITS(1), "simultaneous key priority");

			-- A new core press must be detected while another key is held.
			core_key_n(2) <= '0';
			wait for STABLE_TIME;
			expect_display(DASH, DIGITS(3), "new press with keys held");
			core_key_n <= (others => '1');
			wait for STABLE_TIME;
			expect_display(DASH, DIGITS(3), "held matrix key does not repeat");

			matrix_pressed(14) <= '1';
			wait for STABLE_TIME;
			matrix_pressed(14) <= '0';
			wait for STABLE_TIME;
			expect_display(DASH, DIGITS(3), "held matrix key does not repeat after overlap");

			matrix_pressed(15) <= '0';
			wait for STABLE_TIME;
			matrix_pressed(15) <= '1';
			wait for STABLE_TIME;
			expect_display(DIGITS(1), DIGITS(6), "matrix repress after release");
			report "PASS: all 20 keys, debounce, scan, and overlapping presses" severity note;
		end if;
		finished <= '1';
		wait;
	end process;
end architecture;
