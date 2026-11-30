-- ============================================================================
-- tb_piano : 实验五自检式 testbench
--
-- 加速策略（与 exp2/exp3 同手法）：CLK_FREQ_HZ 12M -> 10k（1 设计秒 = 1ms
--   仿真时间，时钟 100ns）；BEAT_MS 400 保持（一拍 = 0.4ms 仿真）；
--   MODE_SETTLE_MS = 1（拨码稳定窗 1µs）；扫描列驻留 = CLK/1000 = 1µs。
--
-- 按键模型（精确建模矩阵电学行为）：按下的键把行线连到列线
--   （row = col），其余行线保持 1K 上拉的 '1' —— 不是简单地拉低行线，
--   那会造成跨列鬼键，不符合真实电路。
--
-- 验证点：
--   T0 空闲：静音、数码管 '--'、LED 全灭、列扫描轮转、DP=00
--   T1 K1(C4) 按住发声：频率/数码管 01/LED1；松开立即静音
--   T2 K8(C5)：高八度频率、数码管 08、LED4
--   T3 双键同按取最低音（K1+K5 -> C4），松 K1 后切 G4
--   T4 sw1 播放：42 个发声段逐一核对（音高周期 + 时长 + 音间空闲），
--      循环边界 ~1s 长静音 + 重启后回到 C4
--   T5 sw2 加速：发声段时长减半
--   T6 sw1 关闭：立即静音，弹奏恢复可用（K13/A5）
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tb_piano is
end entity tb_piano;

architecture sim of tb_piano is

	constant CLK_PERIOD  : time := 100 ns;
	constant CLK_FREQ_HZ : integer := 10_000;	-- 1 设计秒 = 1ms 仿真
	constant BEAT_MS     : integer := 400;		-- 一拍 = 0.4ms 仿真
	constant WATCHDOG_T  : time := 1 sec;

	signal clk   : std_logic := '0';
	signal row   : std_logic_vector(1 to 4);
	signal col   : std_logic_vector(1 to 4);
	signal beep  : std_logic;
	signal sw1   : std_logic := '0';
	signal sw2   : std_logic := '0';
	signal seg1, seg2 : std_logic_vector(0 to 6);
	signal dp1, dp2, dig1, dig2 : std_logic;
	signal led   : std_logic_vector(1 to 8);
	signal sim_done : boolean := false;

	-- 按下的键集合（TB 侧唯一激励点），bit n-1 = K(n)
	signal held : std_logic_vector(0 to 15) := (others => '0');

begin

	uut : entity work.piano_top
		generic map (
			CLK_FREQ_HZ    => CLK_FREQ_HZ,
			BEAT_MS        => BEAT_MS,
			MODE_SETTLE_MS => 1
		)
		port map (
			clk12m => clk,
			row    => row,
			col    => col,
			beep   => beep,
			sw1    => sw1,
			sw2    => sw2,
			seg1   => seg1,
			seg2   => seg2,
			dp1    => dp1,
			dp2    => dp2,
			dig1   => dig1,
			dig2   => dig2,
			led    => led
		);

	clk_gen : process
	begin
		while not sim_done loop
			clk <= '0';
			wait for CLK_PERIOD / 2;
			clk <= '1';
			wait for CLK_PERIOD / 2;
		end loop;
		wait;
	end process clk_gen;

	-- 看门狗
	watchdog : process
	begin
		wait until sim_done for WATCHDOG_T;
		if not sim_done then
			report "TB: TIMEOUT after " & time'image(WATCHDOG_T) severity failure;
		end if;
		wait;
	end process watchdog;

	-- ------------------------------------------------------------------
	-- 按键电气模型（角色与实机一致）：FPGA 驱动行线，按键把被驱动行线连到列线
	-- （列线 1K 上拉，未连通时读 '1'）
	-- ------------------------------------------------------------------
	key_model : process (row, held)
		variable c : std_logic_vector(1 to 4);
	begin
		for j in 1 to 4 loop
			c(j) := '1';
			for i in 1 to 4 loop
				if held((i - 1) * 4 + j - 1) = '1' then
					c(j) := row(i);
				end if;
			end loop;
		end loop;
		col <= c;
	end process key_model;

	-- ------------------------------------------------------------------
	-- 激励与自检
	-- ------------------------------------------------------------------
	stim : process
		variable fails : integer := 0;
		variable t_ev, t_ev2 : time;
		variable dur : time;

		procedure check(cond : boolean; msg : string) is
		begin
			if cond then
				report "PASS: " & msg;
			else
				report "FAIL: " & msg severity error;
				fails := fails + 1;
			end if;
		end procedure check;

		-- 音符频率（厘赫兹，与 tone_gen 表一致），下标 0 = 静音
		type freq_table_t is array (0 to 16) of integer;
		constant FREQ_CHZ : freq_table_t := (
			 0, 26163, 29366, 32963, 34923, 39200, 44000, 49388,
			 52325, 58733, 65926, 69846, 78399, 88000, 98777, 104650, 117466
		);

		-- 某音符在 TB 时钟下的方波周期（2*N 个时钟）
		function per_of(note : integer) return time is
			variable n : integer;
		begin
			n := (CLK_FREQ_HZ * 100) / (2 * FREQ_CHZ(note));
			return n * 2 * CLK_PERIOD;
		end function per_of;

		-- 小星星乐谱（与 melody_player 的 ROM 一致）
		constant SCORE_LEN : integer := 43;
		type note_table_t is array (0 to SCORE_LEN - 1) of integer;
		type beat_table_t is array (0 to SCORE_LEN - 1) of integer;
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

		-- 数码管段码（TB 侧独立定义，0..6 = a..g）
		type seg_table_t is array (0 to 9) of std_logic_vector(0 to 6);
		constant SEG7_T : seg_table_t := (
			"1111110", "0110000", "1101101", "1111001", "0110011",
			"1011011", "1011111", "1110000", "1111111", "1111011"
		);
		constant SEG_DASH : std_logic_vector(0 to 6) := "0000001";

		-- 期望数码管内容：-1 = '--'，0..9 = 数字
		function tube_seg(v : integer) return std_logic_vector is
		begin
			case v is
				when -1     => return SEG_DASH;
				when others => return SEG7_T(v);
			end case;
		end function tube_seg;

		-- 按住不放的换音是相位连续的（C4 直接变 A4，无静音缝隙）:
		-- 从任意下降沿起逐周期测量，直到周期变为 new_period
		procedure wait_period_becomes(new_period, timeout : time; name : string) is
			variable t_f1, t_f2 : time;
		begin
			wait until falling_edge(beep) for timeout;
			t_f1 := now;
			loop
				wait until falling_edge(beep) for timeout;
				exit when not beep'event;	-- 静音: 音没有切过来
				t_f2 := now;
				exit when abs((t_f2 - t_f1) - new_period) <= new_period / 5;
				t_f1 := t_f2;
			end loop;
			check(beep'event and abs((t_f2 - t_f1) - new_period) <= new_period / 5,
				name & ": period became ~= " & time'image(new_period));
		end procedure wait_period_becomes;

		procedure check_tubes(vl, vr : integer; name : string) is
		begin
			check(seg1 = tube_seg(vl) and seg2 = tube_seg(vr), name);
		end procedure check_tubes;

		-- 手动模式发声核对（按住 = 无限长，只核对周期，不核对时长）。
		-- 若调用时上一段仍在响，先等它结束再等下一段起点。
		procedure expect_tone(period_exp : time; name : string) is
			variable t_f1, t_f2 : time;
		begin
			-- 入场前提: 静音（调用点都在静默期）
			wait until beep = '1' for 5 ms;
			if beep /= '1' then
				check(false, name & ": tone missing");
				return;
			end if;
			wait until falling_edge(beep) for 5 ms;
			t_f1 := now;
			wait until falling_edge(beep) for 5 ms;
			t_f2 := now;
			check(abs((t_f2 - t_f1) - period_exp) <= period_exp / 5,
				name & ": tone period ~= " & time'image(period_exp) &
				" (measured " & time'image(t_f2 - t_f1) & ")");
		end procedure expect_tone;

		-- 播放段核对：音高周期 + 发声时长。末端用"下降沿后 3 个周期内无
		-- 回升"判定结束，返回时刻滞后约 3 个周期（音间空闲断言需计入）。
		-- 若调用时上一段仍在响，先等它结束再等下一段起点。
		procedure expect_burst(period_exp, dur_exp : time;
			check_period : boolean; name : string;
			allow_skip : boolean := true) is
			variable t_rise, t_f1, t_f2, t_end : time;
		begin
			if beep = '1' and allow_skip then
				-- 上一段仍在响: 跳到它真正结束（下降沿后 3 个周期无回升）
				loop
					wait until falling_edge(beep) for period_exp * 6 + 10 us;
					exit when not beep'event;
					wait until beep = '1' for period_exp * 3;
					exit when not beep'event;
				end loop;
			end if;
			wait until beep = '1' for dur_exp * 8;
			if beep /= '1' then
				check(false, name & ": burst missing");
				return;
			end if;
			t_rise := now;
			wait until falling_edge(beep) for dur_exp * 8;
			t_f1 := now;
			wait until falling_edge(beep) for dur_exp * 8;
			t_f2 := now;
			if check_period then
				check(abs((t_f2 - t_f1) - period_exp) <= period_exp / 5,
					name & ": tone period ~= " & time'image(period_exp) &
					" (measured " & time'image(t_f2 - t_f1) & ")");
			end if;
			t_end := t_f2;
			loop
				-- 3 个周期内无回升 = 段结束（音间空闲 0.1s 远大于该窗口）
				wait until beep = '1' for period_exp * 3;
				exit when not beep'event;
				wait until falling_edge(beep) for period_exp * 3;
				exit when not beep'event;
				t_end := now;
			end loop;
			check(abs((t_end - t_rise) - dur_exp) <= dur_exp / 4,
				name & ": burst duration ~= " & time'image(dur_exp) &
				" (measured " & time'image(t_end - t_rise) & ")");
		end procedure expect_burst;

	begin
		report "TB: start (scaled: CLK_FREQ_HZ=" & integer'image(CLK_FREQ_HZ) &
			", BEAT_MS=" & integer'image(BEAT_MS) & ")";

		-- ==============================================================
		-- T0: 空闲
		-- ==============================================================
		report "T0: idle";
		wait for 1 ms;
		check(beep = '0', "T0a beep silent at idle");
		check_tubes(-1, -1, "T0b tubes dash at idle");
		check(dp1 = '0' and dp2 = '0', "T0c DP shows mode 00");
		check(led = "11111111", "T0d LEDs all off at idle");
		-- 行扫描轮转：四行依次出现低电平
		for j in 1 to 4 loop
			wait until row(j) = '0' for 10 us;
			check(row(j) = '0', "T0e row" & integer'image(j) & " scan phase observed");
		end loop;

		-- ==============================================================
		-- T1: K1 = C4 弹奏
		-- ==============================================================
		report "T1: play K1 (C4)";
		held(0) <= '1';
		expect_tone(per_of(1), "T1a C4 tone on key hold");
		check_tubes(0, 1, "T1b tubes show 01");
		check(led(1) = '0' and led(2 to 8) = "1111111",
			"T1c LED1 lights for notes 1-2");
		held(0) <= '0';
		wait for 30 us;		-- > 扫描消抖 8µs
		check(beep = '0', "T1d beep silent after key release");
		check_tubes(-1, -1, "T1e tubes dash after release");
		check(led = "11111111", "T1f LEDs off after release");

		-- ==============================================================
		-- T2: K8 = C5（第二列第 4 行）
		-- ==============================================================
		report "T2: play K8 (C5)";
		held(7) <= '1';
		expect_tone(per_of(8), "T2a C5 tone period (one octave up)");
		check_tubes(0, 8, "T2b tubes show 08");
		check(led(4) = '0' and led(1 to 3) = "111" and led(5 to 8) = "1111",
			"T2c LED4 lights for notes 7-8");
		held(7) <= '0';
		wait for 30 us;
		check(beep = '0', "T2d silent after release");

		-- ==============================================================
		-- T3: 双键取最低音（不同行的两键：同行多键会列驱动竞争，
		--     是矩阵键盘硬件固有限制，单音钢琴无此需求，见 DESIGN.md）
		-- ==============================================================
		report "T3: two keys (different rows) -> lowest note wins";
		held(0) <= '1';		-- K1 = C4（列1 行1）
		held(5) <= '1';		-- K6 = A4（列2 行2）
		expect_tone(per_of(1), "T3a C4 sounds when K1+K6 held");
		held(0) <= '0';		-- 只剩 K6
		wait_period_becomes(per_of(6), 2 ms, "T3b A4 sounds after K1 released");
		held(5) <= '0';
		wait for 30 us;
		check(beep = '0', "T3c silent after all released");

		-- ==============================================================
		-- T4: sw1 播放小星星（42 发声段 + 循环边界）
		-- ==============================================================
		report "T4: melody playback (Twinkle, loop)";
		sw1 <= '1';
		-- 注意: 第一段不等拨码稳定窗就调用——beep 仍为 '0'，首段禁止跳段
		-- (若先等 5µs，note 1 的首个上升沿已过，跳段逻辑会吞掉 note 1)
		for k in 0 to 41 loop
			if BEAT_ROM(k) = 1 then
				expect_burst(per_of(NOTE_ROM(k)), 400 us, true,
					"T4 note " & integer'image(k + 1) & " (N" &
					integer'image(NOTE_ROM(k)) & ")", k > 0);
			else
				expect_burst(per_of(NOTE_ROM(k)), 800 us, true,
					"T4 note " & integer'image(k + 1) & " long (N" &
					integer'image(NOTE_ROM(k)) & ")", k > 0);
			end if;
			-- 音间空闲下限：常规 0.1s；expect_burst 返回时 beep 已低
			wait for 60 us;
			check(beep = '0', "T4 gap after note " & integer'image(k + 1));
		end loop;
		-- 循环边界：结尾休止 0.8s + 空闲 0.1s（比常规空闲长一个量级）
		wait for 700 us;
		check(beep = '0', "T4 loop-boundary silence >= 0.8s");
		-- 重启后第一个音符仍是 C4
		expect_burst(per_of(1), 400 us, true, "T4 loop restarts with C4");

		-- ==============================================================
		-- T5: sw2 加速
		-- ==============================================================
		report "T5: sw2 doubles tempo";
		sw2 <= '1';
		wait for 1.3 ms;	-- > 常速最长段 0.8s + 空闲: 旧速段冲刷完毕
		for k in 1 to 3 loop
			-- 跳过当前段（若有）: 下降沿后 6µs 无回升 = 段结束
			-- （快速段周期 <= 3.8µs，快速音间空闲 = 50µs，窗口夹在中间）
			if beep = '1' then
				loop
					wait until falling_edge(beep) for 6 us;
					exit when not beep'event;
				end loop;
			end if;
			wait until beep = '1' for 1 ms;
			check(beep = '1', "T5 fast burst " & integer'image(k) & " started");
			t_ev := now;
			t_ev2 := t_ev;
			loop
				wait until falling_edge(beep) for 6 us;
				exit when not beep'event;
				t_ev2 := now;
			end loop;
			-- 快速档: 1 拍 = 0.2s，2 拍长音 = 0.4s（乐谱位置随冲刷时点浮动，
			-- 两种都接受；旧速段已在 1.3ms 冲刷中排空，不存在旧速 0.4s）
			dur := t_ev2 - t_ev;
			check((abs(dur - 200 us) <= 50 us) or (abs(dur - 400 us) <= 50 us),
				"T5 fast burst " & integer'image(k) & " duration ~= 0.2s/0.4s (" &
				time'image(dur) & ")");
		end loop;

		-- ==============================================================
		-- T6: sw1 关闭 -> 立即静音，弹奏恢复
		-- ==============================================================
		report "T6: sw1 off stops playback";
		sw2 <= '0';
		sw1 <= '0';
		wait for 5 us;
		wait until beep = '0' for 1 ms;
		check(beep = '0', "T6a beep silent after playback off");
		wait for 300 us;
		check(beep = '0', "T6b stays silent (no queue residue)");
		check_tubes(-1, -1, "T6c tubes dash");
		check(dp1 = '0', "T6d DP1 shows mode off");
		-- 弹奏恢复：K13 = A5（第四列第 1 行）
		held(12) <= '1';
		expect_tone(per_of(13), "T6e A5 sounds in manual mode");
		check_tubes(1, 3, "T6f tubes show 13");
		check(led(7) = '0' and led(1 to 6) = "111111" and led(8) = '1',
			"T6g LED7 lights for notes 13-14");
		held(12) <= '0';
		wait for 30 us;
		check(beep = '0', "T6h silent after release");

		-- 总结
		sim_done <= true;
		if fails = 0 then
			report "TB: ALL CHECKS PASSED";
		else
			report "TB: FAILED with " & integer'image(fails) & " check(s)" severity failure;
		end if;
		wait;
	end process stim;

end architecture sim;
