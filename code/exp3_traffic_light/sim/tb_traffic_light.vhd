-- ============================================================================
-- tb_traffic_light : 实验三自检式 testbench
--
-- 加速策略（与 exp2 同手法）：generic 缩小板级参数，比例关系不变——
--   CLK_FREQ_HZ 12M -> 10k（1 设计秒 = 1ms 仿真时间，时钟 100ns）
--   DEBOUNCE_MS  40 -> 1（消抖 = 10 时钟 = 1µs 仿真）
--   MODE_SETTLE_MS = 1（拨码稳定窗 = 10 时钟 = 1µs 仿真）
--
-- 上电说明：RTL 关键寄存器带声明初值（复位等效态），TB 直接上电观测；
--   板上若综合器不保留初值，Key3 一次复位即可进入确定状态，
--   且未提交窗口（约 1ms）内误显的模式会被稳定窗提交纠正。
--
-- 验证点（决策依据见 DESIGN.md）：
--   T0  sw=00 对等：GA 6s/YA 2s/GB 6s/YB 2s，倒计时 8..1 每秒 -1 连续，
--       两管数值相同（8=8 结构对称），DP=00，DIG 选通
--   T1  sw=01 非对等：次干道绿 2s（非 6s），B 段两管 4..1，DP=01
--   T2  sw=10 黄闪：双向黄，两管 '--'，DP=10
--   T3  黄闪周期 1s（0.5s 亮 0.5s 灭）
--   T4  模式切换立即重启：黄灯段切模式 -> 立即回 A 绿满秒
--   T5  sw=11 保持当前模式（次干道仍 2s），DP 原码显示 11
--   T6  GA 早期行人请求：不打断当前轮，YB 结束插入 PED 3s（两红，倒数 3..1）
--   T7  GB 段请求同样在 YB 结束插入
--   T8  Reset：按住灯全灭 + '--'；松开回 GA 满秒；黄闪中复位后黄闪恢复
--   T9  黄闪期间的行人请求被忽略：回 00 后一轮内无 PED
--   T10 Key1 毛刺（< 消抖）不插入 PED
--   T11 拨码瞬态组合（< 稳定窗）不提交模式、不打断当前 GA 时长
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity tb_traffic_light is
end entity tb_traffic_light;

architecture sim of tb_traffic_light is

	constant CLK_PERIOD : time := 100 ns;		-- TB 时钟
	constant CLK_FREQ_HZ : integer := 10_000;	-- 1 设计秒 = 10k 时钟 = 1ms 仿真
	constant DEBOUNCE_MS : integer := 1;
	constant MODE_SETTLE_MS : integer := 1;

	constant T_SEC : time := 1 ms;	-- 1 设计秒（不叫 SEC，避免遮蔽物理单位 sec）
	constant TOL : time := 200 us;	-- 时序断言容差（边界本应精确到时钟）
	constant WATCHDOG_T : time := 1 sec;

	signal clk   : std_logic := '0';
	signal key1  : std_logic := '1';
	signal key3  : std_logic := '1';
	signal sw1   : std_logic := '0';
	signal sw2   : std_logic := '0';
	signal rgb1_r, rgb1_g, rgb1_b : std_logic;
	signal rgb2_r, rgb2_g, rgb2_b : std_logic;
	signal seg1, seg2 : std_logic_vector(0 to 6);
	signal dp1, dp2, dig1, dig2 : std_logic;
	signal sim_done : boolean := false;

begin

	uut : entity work.traffic_light_top
		generic map (
			CLK_FREQ_HZ    => CLK_FREQ_HZ,
			MAIN_G_S       => 6,
			SEC_G_S        => 2,
			YELLOW_S       => 2,
			PED_S          => 3,
			DEBOUNCE_MS    => DEBOUNCE_MS,
			MODE_SETTLE_MS => MODE_SETTLE_MS
		)
		port map (
			clk12m => clk,
			key1   => key1,
			key3   => key3,
			sw1    => sw1,
			sw2    => sw2,
			rgb1_r => rgb1_r,
			rgb1_g => rgb1_g,
			rgb1_b => rgb1_b,
			rgb2_r => rgb2_r,
			rgb2_g => rgb2_g,
			rgb2_b => rgb2_b,
			seg1   => seg1,
			seg2   => seg2,
			dp1    => dp1,
			dp2    => dp2,
			dig1   => dig1,
			dig2   => dig2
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

	-- 看门狗：正常全程 < 0.3s 仿真时间；挂住则判失败而不是无限等待
	watchdog : process
	begin
		wait until sim_done for WATCHDOG_T;
		if not sim_done then
			report "TB: TIMEOUT after " & time'image(WATCHDOG_T) severity failure;
		end if;
		wait;
	end process watchdog;

	-- ------------------------------------------------------------------
	-- 激励与自检
	-- ------------------------------------------------------------------
	stim : process
		variable fails : integer := 0;
		variable hit, hit2, ok2 : boolean;
		variable t_ev, t_ev2 : time;
		variable t_ga0 : time := 0 ns;	-- T0 锚定：上电后第一个 GA 起点
		variable v : integer;

		-- 断言助手：通过则打印 PASS，失败则计数
		procedure check(cond : boolean; msg : string) is
		begin
			if cond then
				report "PASS: " & msg;
			else
				report "FAIL: " & msg severity error;
				fails := fails + 1;
			end if;
		end procedure check;

		-- 等待信号下一次到达指定电平（只认事件，超时返回 hit=false）
		procedure next_edge(signal s : in std_logic; level : std_logic;
			timeout : time; hit : out boolean; t_at : out time) is
			variable seen : boolean;
		begin
			seen := false;
			while not seen loop
				wait until s'event for timeout;
				if s'event then
					seen := (s = level);
				else
					exit;	-- 超时且无事件
				end if;
			end loop;
			t_at := now;
			hit  := seen;	-- out 形参最后赋值（VHDL-93 不允许读 out 形参）
		end procedure next_edge;

		procedure next_falling(signal s : in std_logic;
			timeout : time; hit : out boolean; t_at : out time) is
		begin
			next_edge(s, '0', timeout, hit, t_at);
		end procedure next_falling;

		procedure next_rising(signal s : in std_logic;
			timeout : time; hit : out boolean; t_at : out time) is
		begin
			next_edge(s, '1', timeout, hit, t_at);
		end procedure next_rising;

		-- 数码管段码（TB 侧独立定义，与 seg_display 表一致，0..6 = a..g）
		type seg_table_t is array (0 to 9) of std_logic_vector(0 to 6);
		constant SEG7_T : seg_table_t := (
			"1111110", "0110000", "1101101", "1111001", "0110011",
			"1011011", "1011111", "1110000", "1111111", "1111011"
		);
		constant SEG_DASH  : std_logic_vector(0 to 6) := "0000001";
		constant SEG_BLANK : std_logic_vector(0 to 6) := "0000000";

		-- 期望数码管内容：-1 = '--'，-2 = 全灭，0..9 = 数字
		function tube_seg(v : integer) return std_logic_vector is
		begin
			case v is
				when -1    => return SEG_DASH;
				when -2    => return SEG_BLANK;
				when others => return SEG7_T(v);
			end case;
		end function tube_seg;

		procedure check_tubes(vl, vr : integer; name : string) is
		begin
			check(seg1 = tube_seg(vl) and seg2 = tube_seg(vr), name);
		end procedure check_tubes;

		-- 灯色检查（引脚低有效；'Y' = 红绿同亮即黄）
		procedure check_light(signal pin_r, pin_g : in std_logic;
			want : character; name : string) is
			variable ok : boolean;
		begin
			case want is
				when 'R'    => ok := (pin_r = '0') and (pin_g = '1');
				when 'G'    => ok := (pin_r = '1') and (pin_g = '0');
				when 'Y'    => ok := (pin_r = '0') and (pin_g = '0');
				when '-'    => ok := (pin_r = '1') and (pin_g = '1');
				when others => ok := false;
			end case;
			check(ok, name);
		end procedure check_light;

		-- 拨码设置并等稳定窗提交（1.2µs << 5µs）
		procedure set_sw(signal s1, s2 : out std_logic; v1, v2 : std_logic) is
		begin
			s1 <= v1;
			s2 <= v2;
			wait for 5 us;
		end procedure set_sw;

		-- 拨码瞬态组合：每档停留 < 稳定窗，不应提交任何模式
		procedure glitch_sw(signal s1, s2 : out std_logic) is
		begin
			s1 <= '1'; s2 <= '0'; wait for 0.4 us;	-- "10" 4 拍
			s1 <= '0'; s2 <= '1'; wait for 0.3 us;	-- "01" 3 拍
			s1 <= '1'; s2 <= '1'; wait for 0.3 us;	-- "11" 3 拍
			s1 <= '0'; s2 <= '0';
			wait for 5 us;
		end procedure glitch_sw;

		-- 带机械抖动的行人按键（抖动 < 消抖，稳定按住 > 消抖）
		procedure press_ped(signal k : out std_logic) is
		begin
			k <= '0'; wait for 0.2 us;
			k <= '1'; wait for 0.1 us;
			k <= '0'; wait for 0.15 us;
			k <= '1'; wait for 0.15 us;
			k <= '0'; wait for 2.5 us;	-- 稳定按住（消抖 1µs）
			k <= '1';
			wait for 2 us;
		end procedure press_ped;

		-- 只有毛刺的"假按键"，不应被锁存
		procedure glitch_ped(signal k : out std_logic) is
		begin
			k <= '0'; wait for 0.3 us;
			k <= '1'; wait for 0.4 us;
			k <= '0'; wait for 0.3 us;
			k <= '1';
			wait for 2 us;
		end procedure glitch_ped;

	begin
		report "TB: start (scaled: CLK_FREQ_HZ=" & integer'image(CLK_FREQ_HZ) &
			", DEBOUNCE_MS=" & integer'image(DEBOUNCE_MS) &
			", MODE_SETTLE_MS=" & integer'image(MODE_SETTLE_MS) & ")";

		-- ==============================================================
		-- T0: sw=00 对等模式上电
		-- ==============================================================
		report "T0: power-up, sw=00 (equal 8s both directions)";
		next_falling(rgb1_g, 10 us, hit, t_ev);	-- 上电后第一个 GA 起点
		check(hit, "T0a A green on after power-up");
		t_ga0 := t_ev;
		if hit then
			check_light(rgb2_r, rgb2_g, 'R', "T0b B red during A green");
			check(dp1 = '0' and dp2 = '0', "T0c DP shows mode 00");
			check(dig1 = '0' and dig2 = '0', "T0d digit selects enabled");
			-- 倒计时连续性：GA+YA 段 8..1 每秒 -1（采样避开整秒边界）
			ok2 := true;
			for k in 0 to 14 loop
				if k = 0 then
					wait for 0.75 ms;
				else
					wait for 0.5 ms;
				end if;
				v := 8 - ((now - t_ev) / T_SEC);
				if seg1 /= tube_seg(v) or seg2 /= tube_seg(v) then
					ok2 := false;
					report "T0e sample at +" & time'image(now - t_ev) &
						": expected " & integer'image(v) severity error;
				end if;
			end loop;
			check(ok2, "T0e countdown 8..1 decrements once per second");
			-- YA 结束 = GA+YA = 8s：A 黄灭转红，B 绿亮
			next_rising(rgb1_g, 3 ms, hit, t_ev);
			check(hit, "T0f A yellow ends at 8s");
			check(hit and (t_ev - t_ga0) >= T_SEC * 8 - TOL and (t_ev - t_ga0) <= T_SEC * 8 + TOL,
				"T0g green+yellow block = 8s");
			if hit then
				wait for 0.2 ms;
				check_light(rgb1_r, rgb1_g, 'R', "T0h A red during B service");
				check_light(rgb2_r, rgb2_g, 'G', "T0i B green in equal mode");
				check_tubes(8, 8, "T0j tubes reload to 8 (equal block = 6+2)");
			end if;
			-- 第二段（GB+YB）= 8s，与第一段对称
			next_falling(rgb1_g, 12 ms, hit2, t_ev2);
			check(hit2 and (t_ev2 - t_ev) >= T_SEC * 8 - TOL and (t_ev2 - t_ev) <= T_SEC * 8 + TOL,
				"T0k second block (red phase) = 8s, cycle 16s total");
		end if;

		-- ==============================================================
		-- T1: sw=01 非对等（主干 8s / 次 4s）
		-- ==============================================================
		report "T1: sw=01 (main 8s / secondary 4s)";
		set_sw(sw1, sw2, '0', '1');
		check_light(rgb1_r, rgb1_g, 'G', "T1a A green after switch");
		check_tubes(8, 8, "T1b tubes reload 8 at new cycle");
		check(dp1 = '0' and dp2 = '1', "T1c DP shows 01");
		next_falling(rgb2_g, 12 ms, hit, t_ev);	-- B 绿亮（GA6+YA2 后）
		check(hit, "T1d B green onset (secondary service)");
		if hit then
			wait for 1.5 ms;
			check_tubes(3, 3, "T1e secondary block counts 4..1 (mid-block 3)");
			next_falling(rgb2_r, 5 ms, hit2, t_ev2);	-- B 黄亮（GB 结束）
			check(hit2, "T1f B yellow onset");
			check(hit2 and (t_ev2 - t_ev) >= T_SEC * 2 - TOL and (t_ev2 - t_ev) <= T_SEC * 2 + TOL,
				"T1g secondary green = 2s (not 6s)");
		end if;

		-- ==============================================================
		-- T2/T3: sw=10 双向黄闪
		-- ==============================================================
		report "T2: sw=10 (yellow flash)";
		set_sw(sw1, sw2, '1', '0');
		-- 黄闪半周期相位在入口处任意（blink 自由运行），轮询一个周期内必有黄亮
		ok2 := false;
		for i in 1 to 20 loop
			if rgb1_r = '0' and rgb1_g = '0' and rgb2_r = '0' and rgb2_g = '0' then
				ok2 := true;
				exit;
			end if;
			wait for 0.1 ms;
		end loop;
		check(ok2, "T2a both directions yellow in flash");
		check_tubes(-1, -1, "T2b tubes show '--' in flash");
		check(dp1 = '1' and dp2 = '0', "T2c DP shows 10");

		report "T3: flash blink timing";
		next_falling(rgb1_r, 3 ms, hit, t_ev);	-- 黄亮起点
		check(hit, "T3a flash drives yellow");
		if hit then
			next_rising(rgb1_g, 3 ms, hit2, t_ev2);
			check(hit2 and (t_ev2 - t_ev) >= T_SEC / 2 - TOL and (t_ev2 - t_ev) <= T_SEC / 2 + TOL,
				"T3b on-half = 0.5s");
			next_falling(rgb1_r, 3 ms, hit, t_ev2);
			check(hit and (t_ev2 - t_ev) >= T_SEC - TOL and (t_ev2 - t_ev) <= T_SEC + TOL,
				"T3c blink period = 1s (board: 1Hz)");
		end if;

		-- ==============================================================
		-- T4: 模式切换立即重启
		-- ==============================================================
		report "T4: mode switch restarts cycle immediately";
		set_sw(sw1, sw2, '0', '1');	-- 回非对等，从 GA 重启
		wait for 6.5 ms;			-- 此时已在 A 黄段（6..8s）
		check_light(rgb1_r, rgb1_g, 'Y', "T4a in A yellow before switch");
		set_sw(sw1, sw2, '0', '0');	-- 切对等：立即回 GA
		check_light(rgb1_r, rgb1_g, 'G', "T4b A green right after switch");
		check_tubes(8, 8, "T4c tubes reload 8");
		t_ev2 := now;
		next_falling(rgb1_r, 10 ms, hit, t_ev);
		check(hit and (t_ev - t_ev2) >= T_SEC * 6 - TOL and (t_ev - t_ev2) <= T_SEC * 6 + TOL,
			"T4d new cycle's yellow onset 6s after switch");

		-- ==============================================================
		-- T5: sw=11 保持当前模式
		-- ==============================================================
		report "T5: sw=11 holds current mode (01)";
		set_sw(sw1, sw2, '0', '1');
		wait for 3 ms;				-- GA 中段
		set_sw(sw1, sw2, '1', '1');	-- 未定义档
		check(dp1 = '1' and dp2 = '1', "T5a DP raw-shows 11");
		t_ev2 := now;
		next_falling(rgb2_g, 12 ms, hit, t_ev);
		check(hit and (t_ev - t_ev2) >= T_SEC * 5 - TOL and (t_ev - t_ev2) <= T_SEC * 5 + TOL,
			"T5b schedule unchanged (B green 5s after switch)");
		if hit then
			next_falling(rgb2_r, 5 ms, hit2, t_ev2);
			check(hit2 and (t_ev2 - t_ev) >= T_SEC * 2 - TOL and (t_ev2 - t_ev) <= T_SEC * 2 + TOL,
				"T5c secondary still 2s (mode held, not equal)");
		end if;

		-- ==============================================================
		-- T6: GA 早期行人请求 -> YB 结束插入 PED
		-- ==============================================================
		report "T6: pedestrian request during early GA";
		set_sw(sw1, sw2, '0', '0');	-- 回对等
		wait for 1 ms;				-- GA 第 1 秒内
		press_ped(key1);
		t_ev2 := now;
		-- 请求不打断当前轮：GA 剩 5s + YA 2s 后 B 绿
		next_falling(rgb2_g, 12 ms, hit, t_ev);
		check(hit and (t_ev - t_ev2) >= T_SEC * 7 - TOL and (t_ev - t_ev2) <= T_SEC * 7 + TOL,
			"T6a request does not interrupt current green");
		-- YB 结束（B 黄灭）后应进 PED
		next_rising(rgb2_g, 12 ms, hit, t_ev);
		check(hit, "T6b B yellow ends (PED or GA follows)");
		if hit then
			wait for 1.5 ms;
			check_light(rgb1_r, rgb1_g, 'R', "T6c A red during PED");
			check_light(rgb2_r, rgb2_g, 'R', "T6d B red during PED");
			check_tubes(2, 2, "T6e tubes count 3..1 in PED (mid 2)");
			next_falling(rgb1_g, 5 ms, hit2, t_ev2);
			check(hit2 and (t_ev2 - t_ev) >= T_SEC * 3 - TOL and (t_ev2 - t_ev) <= T_SEC * 3 + TOL,
				"T6f PED lasts 3s then A green");
			if hit2 then
				wait for 0.2 ms;
				check_tubes(8, 8, "T6g tubes reload 8 after PED");
			end if;
		end if;

		-- ==============================================================
		-- T7: GB 段请求 -> 同样在 YB 结束插入
		-- ==============================================================
		report "T7: pedestrian request during GB";
		next_falling(rgb2_g, 20 ms, hit, t_ev);	-- B 绿亮（GB 起点）
		check(hit, "T7a B green onset");
		press_ped(key1);
		t_ev2 := now;
		next_rising(rgb2_g, 10 ms, hit2, t_ev);	-- YB 结束 -> PED
		check(hit2 and (t_ev - t_ev2) >= T_SEC * 8 - TOL and (t_ev - t_ev2) <= T_SEC * 8 + TOL,
			"T7b PED inserted right after YB (GB 6s rest + YB 2s, equal mode)");
		if hit2 then
			wait for 1.5 ms;
			check_light(rgb1_r, rgb1_g, 'R', "T7c both red in PED");
		end if;

		-- ==============================================================
		-- T8: Reset（评分记录表检查项）
		-- ==============================================================
		report "T8: reset key";
		key3 <= '0';				-- 按住（此时还在 T7 的 PED 中段）
		wait for 3 us;				-- > 消抖 1.2µs
		check(rgb1_r = '1' and rgb1_g = '1' and rgb2_r = '1' and rgb2_g = '1',
			"T8a reset held: all lights off");
		check_tubes(-1, -1, "T8b reset held: tubes dash");
		check(dp1 = '0' and dp2 = '0', "T8c DP stays mode indicator while held");
		key3 <= '1';
		wait for 3 us;				-- 松开经消抖
		check_light(rgb1_r, rgb1_g, 'G', "T8d A green after release");
		check_light(rgb2_r, rgb2_g, 'R', "T8e B red after release");
		check_tubes(8, 8, "T8f tubes reload 8");

		report "T8: reset while flashing";
		set_sw(sw1, sw2, '1', '0');	-- 黄闪
		wait for 1.3 ms;			-- 处于某个半周期
		key3 <= '0';
		wait for 3 us;
		check(rgb1_r = '1' and rgb1_g = '1' and rgb2_r = '1' and rgb2_g = '1',
			"T8g reset held during flash: lights off (not yellow)");
		check(dp1 = '1' and dp2 = '0', "T8h DP still shows 10 while held");
		key3 <= '1';
		wait for 3 us;
		-- 黄闪恢复：2ms 内必有黄亮半周期
		ok2 := false;
		for i in 1 to 20 loop
			wait for 0.1 ms;
			if rgb1_r = '0' and rgb1_g = '0' and rgb2_r = '0' and rgb2_g = '0' then
				ok2 := true;
				exit;
			end if;
		end loop;
		check(ok2, "T8i yellow flash resumes after release (mode re-decoded from sw)");

		-- ==============================================================
		-- T9: 黄闪期间的请求被忽略
		-- ==============================================================
		report "T9: pedestrian request during flash is ignored";
		press_ped(key1);
		set_sw(sw1, sw2, '0', '0');	-- 回对等，重启 GA
		t_ev2 := now;
		next_rising(rgb2_g, 25 ms, hit, t_ev);	-- 本轮 YB 结束
		check(hit, "T9a cycle completes");
		if hit then
			wait for 1.5 ms;
			check_light(rgb1_r, rgb1_g, 'G', "T9b no PED after flash-ignored request");
		end if;

		-- ==============================================================
		-- T10: Key1 毛刺不插入 PED
		-- ==============================================================
		report "T10: glitch-only presses do not latch request";
		glitch_ped(key1);
		t_ev2 := now;
		next_rising(rgb2_g, 25 ms, hit, t_ev);
		check(hit, "T10a cycle completes after glitch");
		if hit then
			wait for 1.5 ms;
			check_light(rgb1_r, rgb1_g, 'G', "T10b no PED after glitch-only press");
		end if;

		-- ==============================================================
		-- T11: 拨码瞬态组合不提交模式
		-- ==============================================================
		report "T11: transient switch combos are filtered";
		next_falling(rgb1_g, 25 ms, hit, t_ev);	-- 锚定一个 GA 起点
		check(hit, "T11a anchored GA onset");
		if hit then
			glitch_sw(sw1, sw2);
			next_falling(rgb1_r, 10 ms, hit2, t_ev2);
			check(hit2 and (t_ev2 - t_ev) >= T_SEC * 6 - TOL and (t_ev2 - t_ev) <= T_SEC * 6 + TOL,
				"T11b GA still 6s (no mode commit, no restart)");
		end if;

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
