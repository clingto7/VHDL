-- ============================================================================
-- piano_top : 实验五 基于无源蜂鸣器和矩阵按键的电子琴系统 顶层
--
-- 板级连接（核心板插底板；引脚经底板原理图 V2.1 核对）：
--   clk12m : C1           - 12MHz 晶振
--   col1-4 : L3 N5 P6 N6  - 矩阵键盘列（FPGA 驱动，扫描列 '0'）
--   row1-4 : P7 N7 P8 N8  - 矩阵键盘行（1K 上拉，按下读 '0'）
--   beep   : P13          - 蜂鸣器（NPN 驱动，高电平发声）
--   sw1/sw2: M7 / M8      - 模式（弹奏/播放）/ 播放速度（常速/快速），ON='1'
--   seg1/2 + dp/dig      - 核心板双数码管（同 exp2/exp3，已实测极性）
--   led1-8 : N13 M12 P12 M11 P11 N10 N9 P9 - 音高流水（低有效）
--
-- 行为摘要（完整决策见 DESIGN.md）：
--   sw1=OFF 弹奏：按住矩阵键发声（16 音符 C4..D6），松开停
--   sw1=ON  播放：循环播放小星星，sw2 选常速/快速；播放中矩阵键忽略
--   数码管：发声时显示音符编号 01..16（十位/个位分两管），静音 '--'
--   LED   : 2 音符对应 1 灯（音 1-2→LED1 ... 15-16→LED8），发声时点亮
--   DP    : dp1=sw1、dp2=sw2 原码指示
--
-- 仿真加速：generic 可在 testbench 中缩小（板上综合使用默认值）。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity piano_top is
	generic (
		CLK_FREQ_HZ    : integer := 12_000_000;
		BEAT_MS        : integer := 400;	-- 常速一拍时长
		MODE_SETTLE_MS : integer := 1		-- 拨码稳定窗
	);
	port (
		clk12m : in  std_logic;
		row    : out std_logic_vector(1 to 4);	-- 行线驱动，轮转拉低（V2.2 实测角色）
		col    : in  std_logic_vector(1 to 4);	-- 列线读取，'0' = 选中行有键
		beep   : out std_logic;
		sw1    : in  std_logic;		-- OFF 弹奏 / ON 播放
		sw2    : in  std_logic;		-- OFF 常速 / ON 快速（BEAT_MS/2）
		seg1   : out std_logic_vector(0 to 6);
		seg2   : out std_logic_vector(0 to 6);
		dp1    : out std_logic;
		dp2    : out std_logic;
		dig1   : out std_logic;
		dig2   : out std_logic;
		led    : out std_logic_vector(1 to 8)	-- 音高流水，低有效
	);
end entity piano_top;

architecture rtl of piano_top is

	-- 拨码同步
	constant SETTLE_CLKS : integer := (CLK_FREQ_HZ / 1000) * MODE_SETTLE_MS;

	signal sw1_s0, sw1_s1 : std_logic := '0';
	signal sw2_s0, sw2_s1 : std_logic := '0';
	signal sw1_q          : std_logic := '0';	-- 提交后的模式/速度
	signal sw2_q          : std_logic := '0';
	signal settle_cnt     : integer range 0 to SETTLE_CLKS := 0;

	signal key_note    : integer range 0 to 16;	-- 矩阵键盘当前音符
	signal key_pressed : std_logic;
	signal mel_note    : integer range 0 to 16;
	signal mel_sound   : std_logic;
	signal cur_note    : integer range 0 to 16;	-- 送音调发生器的音符
	signal snd_en      : std_logic;
	signal sounding    : std_logic;		-- '1' = 蜂鸣器在发声（含音高）
	signal seg_note    : integer range 0 to 16;
	signal seg_tens    : integer range 0 to 15;	-- VHDL-93 端口不允许表达式
	signal seg_ones    : integer range 0 to 15;
	signal disp_dash   : std_logic;

begin

	-- ------------------------------------------------------------------
	-- 拨码两级同步 + 稳定窗提交（沿用实验三手法）
	-- ------------------------------------------------------------------
	sync_proc : process (clk12m)
	begin
		if rising_edge(clk12m) then
			sw1_s0 <= sw1;
			sw1_s1 <= sw1_s0;
			sw2_s0 <= sw2;
			sw2_s1 <= sw2_s0;
		end if;
	end process sync_proc;

	settle_proc : process (clk12m)
	begin
		if rising_edge(clk12m) then
			if sw1_s1 /= sw1_q or sw2_s1 /= sw2_q then
				if settle_cnt = SETTLE_CLKS then
					sw1_q <= sw1_s1;
					sw2_q <= sw2_s1;
				else
					settle_cnt <= settle_cnt + 1;
				end if;
			else
				settle_cnt <= 0;
			end if;
		end if;
	end process settle_proc;

	-- ------------------------------------------------------------------
	-- 矩阵键盘扫描（弹奏模式音源）
	-- ------------------------------------------------------------------
	u_keypad : entity work.matrix_keypad
		generic map (
			CLK_FREQ_HZ => CLK_FREQ_HZ
		)
		port map (
			clk     => clk12m,
			row     => row,
			col     => col,
			note    => key_note,
			pressed => key_pressed
		);

	-- ------------------------------------------------------------------
	-- 乐谱播放（播放模式音源）
	-- ------------------------------------------------------------------
	u_player : entity work.melody_player
		generic map (
			CLK_FREQ_HZ  => CLK_FREQ_HZ,
			BEAT_MS      => BEAT_MS,
			FAST_BEAT_MS => BEAT_MS / 2
		)
		port map (
			clk     => clk12m,
			play_en => sw1_q,
			fast    => sw2_q,
			note    => mel_note,
			sound   => mel_sound
		);

	-- ------------------------------------------------------------------
	-- 音源选择（互斥）：播放优先，弹奏仅在非播放时有效。
	-- 注意播放模式的使能必须取 mel_sound —— 否则音间空闲不静音，
	-- 连续相同音调会连成一片（参考文档明确要求音间空闲）。
	-- ------------------------------------------------------------------
	cur_note <= mel_note when sw1_q = '1' else key_note;
	snd_en   <= '1' when (sw1_q = '1' and mel_sound = '1') or
		(sw1_q = '0' and key_pressed = '1') else '0';

	u_tone : entity work.tone_gen
		generic map (
			CLK_FREQ_HZ => CLK_FREQ_HZ
		)
		port map (
			clk      => clk12m,
			note     => cur_note,
			sound_en => snd_en,
			beep     => beep
		);

	-- 蜂鸣器实际发声判定：发声阶段且音符有效（休止符静音段不算）
	sounding <= '1' when snd_en = '1' and cur_note /= 0 else '0';

	-- ------------------------------------------------------------------
	-- 数码管：发声显示音符编号（十位/个位），静音 '--'
	-- ------------------------------------------------------------------
	seg_note  <= cur_note when sounding = '1' else 0;
	-- 十位/个位用比较+减法（实测 LSE 对 / 的综合给错值、mod 恰好对，
	-- 为避开综合器除法实现，统一不用除法/取模）
	seg_tens  <= 1 when seg_note >= 10 else 0;
	seg_ones  <= seg_note when seg_note < 10 else seg_note - 10;
	disp_dash <= not sounding;

	u_disp : entity work.seg_display
		port map (
			clk       => clk12m,
			val_a     => seg_tens,
			val_b     => seg_ones,
			dash      => disp_dash,
			mode_bit1 => sw1_q,
			mode_bit2 => sw2_q,
			seg1      => seg1,
			seg2      => seg2,
			dp1       => dp1,
			dp2       => dp2,
			dig1      => dig1,
			dig2      => dig2
		);

	-- ------------------------------------------------------------------
	-- LED 音高流水：2 音符对应 1 灯（音 1-2 -> LED1 ... 15-16 -> LED8）
	-- ------------------------------------------------------------------
	led_proc : process (sounding, cur_note)
		variable pos : integer range 1 to 8;
	begin
		if sounding = '1' and cur_note > 0 then
			pos := (cur_note + 1) / 2;	-- 2 音符对应 1 灯
		else
			pos := 1;
		end if;
		for k in 1 to 8 loop
			if sounding = '1' and cur_note > 0 and k = pos then
				led(k) <= '0';	-- 板上低电平点亮
			else
				led(k) <= '1';
			end if;
		end loop;
	end process led_proc;

end architecture rtl;
