-- ============================================================================
-- melody_player : 乐谱自动播放（小星星，无缝循环）
--
-- 乐谱（参考文档指定曲目）：6 行 x 7 音，行末长音 2 拍，结尾 2 拍休止
--   作为循环边界。音符编号同 tone_gen（0 = 休止）。
--
-- 时序：每拍 beat_clks = CLK_FREQ_HZ x BEAT_MS / 1000（要求 >= 4）；音符发声
--   其时长后插入 PAUSE = beat_clks/4 的空闲（参考文档要求：连续相同音调必须
--   靠空闲分辨）；休止符后不再额外插空闲。长音 2 拍用条件加倍实现（无乘法）。
--
-- play_en = '0' 立即回起点静音；'1' 从第一个音符开始循环播放。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity melody_player is
	generic (
		CLK_FREQ_HZ  : integer := 12_000_000;
		BEAT_MS      : integer := 400;	-- 常速一拍（板级默认 400ms）
		FAST_BEAT_MS : integer := 200		-- 快速一拍
	);
	port (
		clk     : in  std_logic;
		play_en : in  std_logic;
		fast    : in  std_logic;			-- '1' = 快速档
		note    : out integer range 0 to 16;	-- 当前发声音符
		sound   : out std_logic			-- '1' = 发声阶段（含休止符的静音段）
	);
end entity melody_player;

architecture rtl of melody_player is

	constant BEAT_CLKS   : integer := CLK_FREQ_HZ * BEAT_MS / 1000;
	constant FAST_CLKS   : integer := CLK_FREQ_HZ * FAST_BEAT_MS / 1000;
	constant SCORE_LEN   : integer := 43;	-- 42 音符 + 结尾休止

	type note_table_t is array (0 to SCORE_LEN - 1) of integer range 0 to 16;
	type beat_table_t is array (0 to SCORE_LEN - 1) of integer range 1 to 2;

	-- 小星星：C C G G A A G(2) / F F E E D D C(2) / G G F F E E D(2)
	--         / G G F F E E D(2) / C C G G A A G(2) / F F E E D D C(2) / 休止(2)
	constant NOTE_ROM : note_table_t := (
		 1, 1, 5, 5, 6, 6, 5,
		 4, 4, 3, 3, 2, 2, 1,
		 5, 5, 4, 4, 3, 3, 2,
		 5, 5, 4, 4, 3, 3, 2,
		 1, 1, 5, 5, 6, 6, 5,
		 4, 4, 3, 3, 2, 2, 1,
		 0
	);
	constant BEAT_ROM : beat_table_t := (
		1, 1, 1, 1, 1, 1, 2,
		1, 1, 1, 1, 1, 1, 2,
		1, 1, 1, 1, 1, 1, 2,
		1, 1, 1, 1, 1, 1, 2,
		1, 1, 1, 1, 1, 1, 2,
		1, 1, 1, 1, 1, 1, 2,
		2
	);

	type phase_t is (P_SOUND, P_PAUSE);
	signal phase   : phase_t := P_PAUSE;
	signal idx     : integer range 0 to SCORE_LEN - 1 := SCORE_LEN - 1;
	signal dur_cnt : integer range 0 to 2 * BEAT_CLKS - 1 := 0;

begin

	player_proc : process (clk)
		variable v_next   : integer range 0 to SCORE_LEN - 1;
		variable beat_now : integer range 1 to BEAT_CLKS;
	begin
		if rising_edge(clk) then
			if play_en = '0' then
				-- 复位到"条目 0 的空闲前夜"：使能后第一个时钟即进入条目 0 发声
				idx     <= SCORE_LEN - 1;
				phase   <= P_PAUSE;
				dur_cnt <= 0;
				sound   <= '0';
				note    <= 0;
			elsif dur_cnt = 0 then
				if phase = P_SOUND then
					-- 发声完 -> 音间空闲
					phase   <= P_PAUSE;
					if fast = '1' then
						dur_cnt <= FAST_CLKS / 4 - 1;
					else
						dur_cnt <= BEAT_CLKS / 4 - 1;
					end if;
					sound   <= '0';
				else
					-- 空闲完 -> 下一音符发声（注意先算 v_next 再取 ROM）
					if idx = SCORE_LEN - 1 then
						v_next := 0;
					else
						v_next := idx + 1;
					end if;
					idx   <= v_next;
					phase <= P_SOUND;
					sound <= '1';
					note  <= NOTE_ROM(v_next);
					if fast = '1' then
						beat_now := FAST_CLKS;
					else
						beat_now := BEAT_CLKS;
					end if;
					if BEAT_ROM(v_next) = 1 then
						dur_cnt <= beat_now - 1;
					else
						dur_cnt <= beat_now * 2 - 1;
					end if;
				end if;
			else
				dur_cnt <= dur_cnt - 1;
			end if;
		end if;
	end process player_proc;

end architecture rtl;
