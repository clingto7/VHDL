library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 扫描方式: 按列（列线轮转驱动低，读行线；行输入开内部弱上拉）。
-- 原按行扫描版本见 git 历史；两种方向下键位编号与显示完全一致
-- （检测现场修改演示项）。
entity lab1_keypad is
	generic (
		ROW_CYCLES     : positive := 12000;
		DEBOUNCE_FRAMES : positive := 10
	);
	port (
		clk_12m    : in  std_logic;
		core_key_n : in  std_logic_vector(3 downto 0);
		matrix_row : in  std_logic_vector(3 downto 0);	-- 行线读取，弱上拉，'0' = 活动列有键
		matrix_col : out std_logic_vector(3 downto 0);	-- 列线驱动，轮转拉低
		digit_1    : out std_logic;
		digit_2    : out std_logic;
		seg_1      : out std_logic_vector(7 downto 0);
		seg_2      : out std_logic_vector(7 downto 0)
	);
end entity;

architecture rtl of lab1_keypad is
	subtype glyph_pair is string(1 to 2);
	type label_table is array (positive range <>) of glyph_pair;

	-- Edit these two tables to change the symbols shown for a key.
	constant CORE_LABELS : label_table(1 to 4) := ("-1", "-2", "-3", "-4");
	constant MATRIX_LABELS : label_table(1 to 16) := (
		"01", "02", "03", "04",
		"05", "06", "07", "08",
		"09", "10", "11", "12",
		"13", "14", "15", "16"
	);

	-- Common cathode: bit 0 is segment A, bit 6 is G, bit 7 is DP.
	function segments(glyph : character) return std_logic_vector is
	begin
		case glyph is
			when '0' => return x"3F";
			when '1' => return x"06";
			when '2' => return x"5B";
			when '3' => return x"4F";
			when '4' => return x"66";
			when '5' => return x"6D";
			when '6' => return x"7D";
			when '7' => return x"07";
			when '8' => return x"7F";
			when '9' => return x"6F";
			when 'A' => return x"77";
			when 'b' => return x"7C";
			when 'C' => return x"39";
			when 'd' => return x"5E";
			when 'E' => return x"79";
			when 'F' => return x"71";
			when '-' => return x"40";
			when '.' => return x"80";
			when others => return x"00";
		end case;
	end function;

	type segment_table is array (natural range <>) of std_logic_vector(15 downto 0);

	function encode_labels(labels : label_table) return segment_table is
		variable encoded : segment_table(labels'range);
	begin
		for key in labels'range loop
			encoded(key) := segments(labels(key)(1)) & segments(labels(key)(2));
		end loop;
		return encoded;
	end function;

	constant DISPLAY_SEGMENTS : segment_table(0 to 20) :=
		segment_table'(0 => segments('-') & segments('-')) &
		encode_labels(MATRIX_LABELS) & encode_labels(CORE_LABELS);

	constant NO_MATRIX_KEY    : natural := 0;
	constant MULTI_MATRIX_KEY : natural := 17;
	signal core_meta, core_sync : std_logic_vector(3 downto 0) := (others => '1');
	signal row_meta, row_sync   : std_logic_vector(3 downto 0) := (others => '1');
	signal core_pressed         : std_logic_vector(3 downto 0);
	signal core_stable, core_changed : std_logic_vector(3 downto 0);

	signal col_index    : natural range 0 to 3 := 0;
	signal col_cycles_elapsed : natural range 0 to ROW_CYCLES - 1 := 0;
	signal matrix_scan  : std_logic_vector(15 downto 0) := (others => '0');
	signal frame_ready  : std_logic := '0';
	signal matrix_sample, matrix_stable : std_logic_vector(4 downto 0);
	signal matrix_changed : std_logic;
	signal displayed_key : natural range DISPLAY_SEGMENTS'range := 0;
	signal display_pattern : std_logic_vector(15 downto 0);
begin
	-- Each digit has its own segment pins and stays enabled.
	digit_1 <= '0';
	digit_2 <= '0';
	display_pattern <= DISPLAY_SEGMENTS(displayed_key);
	seg_1 <= display_pattern(15 downto 8);
	seg_2 <= display_pattern(7 downto 0);

	core_pressed <= not core_sync;

	col_outputs : for c in 0 to 3 generate
		-- 按列扫描: 活动列驱动低，空闲列驱动高电平（推挽高电平压掉
		-- 同行多键经开关的鬼键路径；行线读取侧开内部弱上拉）
		matrix_col(c) <= '0' when col_index = c else '1';
	end generate;

	process (clk_12m)
	begin
		if rising_edge(clk_12m) then
			core_meta <= core_key_n;
			core_sync <= core_meta;
			row_meta <= matrix_row;
			row_sync <= row_meta;
		end if;
	end process;

	process (clk_12m)
	begin
		if rising_edge(clk_12m) then
			frame_ready <= '0';
			if col_cycles_elapsed = ROW_CYCLES - 1 then
				col_cycles_elapsed <= 0;
				-- Sample at the end of the column dwell, after the inputs settle.
				-- 跨步写回: 键位 bit = (行-1)*4 + (列-1)，K1..K16 编号与显示不变
				for r in 0 to 3 loop
					matrix_scan(r * 4 + col_index) <= not row_sync(r);
				end loop;
				if col_index = 3 then
					col_index <= 0;
					frame_ready <= '1';
				else
					col_index <= col_index + 1;
				end if;
			else
				col_cycles_elapsed <= col_cycles_elapsed + 1;
			end if;
		end if;
	end process;

	process (matrix_scan, matrix_stable)
		variable key_number : natural range 0 to MULTI_MATRIX_KEY;
	begin
		key_number := NO_MATRIX_KEY;
		for key in matrix_scan'range loop
			if matrix_scan(key) = '1' then
				if key_number = NO_MATRIX_KEY then
					key_number := key + 1;
				else
					key_number := MULTI_MATRIX_KEY;
				end if;
			end if;
		end loop;
		if key_number = MULTI_MATRIX_KEY then
			-- Keep the accepted key and restart qualification after ambiguity.
			matrix_sample <= matrix_stable;
		else
			matrix_sample <= std_logic_vector(to_unsigned(key_number, matrix_sample'length));
		end if;
	end process;

	core_filters : for key in core_pressed'range generate
		filter_key : entity work.key_debounce
			generic map (
				WIDTH => 1,
				STABLE_INTERVALS => DEBOUNCE_FRAMES
			)
			port map (
				clk => clk_12m,
				sample_en => frame_ready,
				sample_value(0) => core_pressed(key),
				stable_value(0) => core_stable(key),
				changed => core_changed(key)
			);
	end generate;

	filter_matrix : entity work.key_debounce
		generic map (
			WIDTH => matrix_sample'length,
			STABLE_INTERVALS => DEBOUNCE_FRAMES
		)
		port map (
			clk => clk_12m,
			sample_en => frame_ready,
			sample_value => matrix_sample,
			stable_value => matrix_stable,
			changed => matrix_changed
		);

	process (clk_12m)
		variable key_number : natural;
	begin
		if rising_edge(clk_12m) then
			if matrix_changed = '1' then
				key_number := to_integer(unsigned(matrix_stable));
				if key_number >= 1 and key_number <= 16 then
					displayed_key <= key_number;
				end if;
			end if;

			-- Each update is a press event. Core keys win simultaneous events,
			-- with the lowest key number first. Release keeps the last label.
			for key in core_stable'range loop
				if core_changed(key) = '1' and core_stable(key) = '1' then
					displayed_key <= MATRIX_LABELS'length + key + 1;
				end if;
			end loop;
		end if;
	end process;
end architecture;
