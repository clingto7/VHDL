-- ============================================================================
-- traffic_fsm : 实验三交通灯 FSM 核心相位/计时/行人逻辑
--
-- 相位循环（三段式描述中的状态集合，见 DESIGN.md）：
--   S_GA  A绿B红   时长 = MAIN_G_S（主干道绿，两模式同）
--   S_YA  A黄B红   时长 = YELLOW_S
--   S_GB  A红B绿   时长 = 对等模式 MAIN_G_S / 非对等模式 SEC_G_S
--   S_YB  A红B黄   时长 = YELLOW_S
--   S_PED  双向红   时长 = PED_S，仅在 YB 结束且行人请求已锁存时插入
--   S_FLASH 双向黄闪 自循环，只能由模式提交离开
--
-- 模式（拨码 ON='1'，经两级同步 + 稳定窗提交）：
--   "00" 对等    "01" 非对等    "10" 黄闪    "11" 保持当前模式
--   提交时刻产生单拍 mode_chg：FSM 立即重启到新模式序列起点，未决行人请求作废。
--   复位默认对等模式；上电拨码即 "11" 时落到该默认（DESIGN.md 第 2 节）。
--
-- 倒计时显示（两管数值按 8=8 结构恒相同，见 DESIGN.md 第 4 节）：
--   每管显示本方向当前时段（服务段=绿+黄，或等待段=对向服务段）的剩余秒数，
--   在时段起点重载、每秒递减；黄闪/复位期间输出 dash 由数码管模块显示 '--'。
--
-- 输出极性约定：灯色输出为内部高有效逻辑（'1'=亮），黄色 = 红+绿同亮；
--   共阳板级低有效的取反在顶层统一做。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity traffic_fsm is
	generic (
		CLK_FREQ_HZ    : integer := 12_000_000;	-- 系统时钟频率
		MAIN_G_S       : integer := 6;			-- 主干道绿灯秒数
		SEC_G_S        : integer := 2;			-- 次干道绿灯秒数（非对等模式）
		YELLOW_S       : integer := 2;			-- 黄灯秒数（双向统一）
		PED_S          : integer := 3;			-- 行人相位秒数
		MODE_SETTLE_MS : integer := 1			-- 拨码稳定窗（毫秒）
	);
	port (
		clk     : in  std_logic;
		rst_n   : in  std_logic;		-- Key3 消抖电平，'0' = 复位按住
		sw1     : in  std_logic;		-- 拨码 1，ON = '1'
		sw2     : in  std_logic;		-- 拨码 2，ON = '1'
		key_ped : in  std_logic;		-- 行人请求（Key1 按下单拍脉冲）
		-- 灯色输出，内部高有效；黄色由顶层拆成红+绿两通道
		a_r     : out std_logic;
		a_g     : out std_logic;
		a_y     : out std_logic;
		b_r     : out std_logic;
		b_g     : out std_logic;
		b_y     : out std_logic;
		-- 两方向剩余秒数（当前时段整段倒数）
		cnt_a   : out integer range 0 to 15;
		cnt_b   : out integer range 0 to 15;
		dash    : out std_logic;		-- '1' = 黄闪/复位，数码管显示 '--'
		dp1     : out std_logic;		-- 模式原码指示 = sw1 同步值
		dp2     : out std_logic			-- 模式原码指示 = sw2 同步值
	);
end entity traffic_fsm;

architecture rtl of traffic_fsm is

	type state_t is (S_GA, S_YA, S_GB, S_YB, S_PED, S_FLASH);

	-- 拨码稳定窗的时钟数
	constant SETTLE_CLKS : integer := (CLK_FREQ_HZ / 1000) * MODE_SETTLE_MS;

	signal state    : state_t := S_GA;		-- 现态
	signal nstate   : state_t;				-- 次态（组合）
	signal at_last  : boolean;				-- 现态是否处于最后一秒（组合）

	signal tick_cnt : integer range 0 to CLK_FREQ_HZ - 1 := 0;
	signal sec_tick : std_logic := '0';		-- 每满一秒的单拍脉冲
	signal sec_cnt  : integer range 0 to 31 := 0;	-- 现态内已过秒数

	signal gb_secs  : integer;				-- B 绿时长（随模式）
	signal rem_a    : integer range 0 to 15 := MAIN_G_S + YELLOW_S;
	signal rem_b    : integer range 0 to 15 := MAIN_G_S + YELLOW_S;

	signal ped_req  : std_logic := '0';		-- 行人请求锁存

	-- 黄闪半秒翻转
	signal blink_cnt : integer range 0 to CLK_FREQ_HZ / 2 - 1 := 0;
	signal blink_q   : std_logic := '0';

	-- 拨码同步与模式提交
	signal sw1_s0, sw1_s1 : std_logic := '0';
	signal sw2_s0, sw2_s1 : std_logic := '0';
	signal sw_code        : std_logic_vector(1 downto 0);
	signal code_prev      : std_logic_vector(1 downto 0) := "00";
	signal want_equal     : std_logic;
	signal want_flash     : std_logic;
	signal want_valid     : std_logic;
	signal want_chg       : std_logic;
	signal md_equal       : std_logic := '1';	-- 上电默认对等
	signal md_flash       : std_logic := '0';
	signal settle_cnt     : integer range 0 to SETTLE_CLKS := 0;
	signal mode_chg       : std_logic := '0';	-- 模式提交单拍脉冲

	signal dash_r : std_logic := '1';		-- 复位态显示 '--'

begin

	-- ------------------------------------------------------------------
	-- 拨码同步与模式提交（三段式之外的独立时序小节）
	-- ------------------------------------------------------------------
	sw_code    <= sw1_s1 & sw2_s1;	-- "00"对等 "01"非对等 "10"黄闪 "11"保持
	want_equal <= '1' when sw_code = "00" else '0';
	want_flash <= '1' when sw_code = "10" else '0';
	want_valid <= '0' when sw_code = "11" else '1';
	want_chg   <= '1' when want_valid = '1' and
		(want_equal /= md_equal or want_flash /= md_flash) else '0';

	sync_proc : process (clk)
	begin
		if rising_edge(clk) then
			sw1_s0 <= sw1;
			sw1_s1 <= sw1_s0;
			sw2_s0 <= sw2;
			sw2_s1 <= sw2_s0;
		end if;
	end process sync_proc;

	-- 新模式须连续稳定 SETTLE 拍才提交；拨码抖动/瞬态组合都会重置窗口
	mode_proc : process (clk, rst_n)
	begin
		if rst_n = '0' then
			md_equal   <= '1';
			md_flash   <= '0';
			settle_cnt <= 0;
			mode_chg   <= '0';
			code_prev  <= "00";
		elsif rising_edge(clk) then
			mode_chg <= '0';
			if sw_code /= code_prev then
				settle_cnt <= 0;
			elsif want_chg = '1' then
				if settle_cnt = SETTLE_CLKS then
					md_equal <= want_equal;
					md_flash <= want_flash;
					mode_chg <= '1';
				else
					settle_cnt <= settle_cnt + 1;
				end if;
			else
				settle_cnt <= 0;
			end if;
			code_prev <= sw_code;
		end if;
	end process mode_proc;

	-- ------------------------------------------------------------------
	-- 第二段：次态与"最后一秒"判定（纯组合，全路径默认赋值，无锁存）
	-- ------------------------------------------------------------------
	gb_secs <= MAIN_G_S when md_equal = '1' else SEC_G_S;

	comb_proc : process (state, sec_cnt, gb_secs, ped_req)
	begin
		nstate  <= state;
		at_last <= false;
		case state is
			when S_GA =>
				if sec_cnt = MAIN_G_S - 1 then
					nstate  <= S_YA;
					at_last <= true;
				end if;
			when S_YA =>
				if sec_cnt = YELLOW_S - 1 then
					nstate  <= S_GB;
					at_last <= true;
				end if;
			when S_GB =>
				if sec_cnt = gb_secs - 1 then
					nstate  <= S_YB;
					at_last <= true;
				end if;
			when S_YB =>
				if sec_cnt = YELLOW_S - 1 then
					at_last <= true;
					if ped_req = '1' then
						nstate <= S_PED;	-- 行人相位插在循环边界
					else
						nstate <= S_GA;
					end if;
				end if;
			when S_PED =>
				if sec_cnt = PED_S - 1 then
					nstate  <= S_GA;
					at_last <= true;
				end if;
			when S_FLASH =>
				null;	-- 黄闪自循环，只能由模式提交离开
		end case;
	end process comb_proc;

	-- ------------------------------------------------------------------
	-- 第一段：状态寄存 + 秒节拍 + 倒计时（异步复位）
	-- ------------------------------------------------------------------
	seq_proc : process (clk, rst_n)
	begin
		if rst_n = '0' then
			state   <= S_GA;
			sec_cnt <= 0;
			tick_cnt <= 0;
			sec_tick <= '0';
			rem_a   <= MAIN_G_S + YELLOW_S;
			rem_b   <= MAIN_G_S + YELLOW_S;
			ped_req <= '0';
		elsif rising_edge(clk) then
			-- 秒节拍：数满一秒时钟数产生单拍脉冲
			if tick_cnt = CLK_FREQ_HZ - 1 then
				tick_cnt <= 0;
				sec_tick <= '1';
			else
				tick_cnt <= tick_cnt + 1;
				sec_tick <= '0';
			end if;

			-- 行人请求锁存（黄闪状态忽略，见 DESIGN.md 第 3 节）
			if key_ped = '1' and state /= S_FLASH then
				ped_req <= '1';
			end if;

			if mode_chg = '1' then
				-- 模式提交：立即重启，未决请求作废（DESIGN.md 第 2/3 节）
				tick_cnt <= 0;
				sec_tick <= '0';
				sec_cnt  <= 0;
				ped_req  <= '0';
				if md_flash = '1' then
					state <= S_FLASH;
				else
					state <= S_GA;
					rem_a <= MAIN_G_S + YELLOW_S;
					rem_b <= MAIN_G_S + YELLOW_S;
				end if;
			elsif sec_tick = '1' and state /= S_FLASH then
				-- 黄闪不倒数；正常状态每秒推进
				if rem_a > 0 then
					rem_a <= rem_a - 1;
				end if;
				if rem_b > 0 then
					rem_b <= rem_b - 1;
				end if;
				if at_last then
					sec_cnt <= 0;
					state   <= nstate;
					case nstate is
						when S_GA =>	-- A 服务段 / B 等待段，同起点重载
							rem_a <= MAIN_G_S + YELLOW_S;
							rem_b <= MAIN_G_S + YELLOW_S;
						when S_GB =>	-- B 服务段 / A 等待段
							rem_a <= gb_secs + YELLOW_S;
							rem_b <= gb_secs + YELLOW_S;
						when S_PED =>	-- 行人相位两管同步倒数
							rem_a <= PED_S;
							rem_b <= PED_S;
						when others =>
							null;	-- YA/YB 延续当前时段，不重载
					end case;
					if state = S_PED then
						ped_req <= '0';	-- 行人相位完成，清请求
					end if;
				else
					sec_cnt <= sec_cnt + 1;
				end if;
			end if;
		end if;
	end process seq_proc;

	-- 黄闪半秒翻转（自由运行，仅 S_FLASH 使用）
	blink_proc : process (clk)
	begin
		if rising_edge(clk) then
			if blink_cnt = CLK_FREQ_HZ / 2 - 1 then
				blink_cnt <= 0;
				blink_q   <= not blink_q;
			else
				blink_cnt <= blink_cnt + 1;
			end if;
		end if;
	end process blink_proc;

	-- ------------------------------------------------------------------
	-- 第三段：状态译码 -> 寄存输出（防毛刺直上引脚）
	-- ------------------------------------------------------------------
	outp_proc : process (clk, rst_n)
	begin
		if rst_n = '0' then
			a_r <= '0'; a_g <= '0'; a_y <= '0';
			b_r <= '0'; b_g <= '0'; b_y <= '0';
			dash_r <= '1';	-- 复位按住：灯全灭 + 数码管 '--'
		elsif rising_edge(clk) then
			a_r <= '0'; a_g <= '0'; a_y <= '0';
			b_r <= '0'; b_g <= '0'; b_y <= '0';
			case state is
				when S_GA =>
					a_g <= '1'; b_r <= '1';
				when S_YA =>
					a_y <= '1'; b_r <= '1';
				when S_GB =>
					a_r <= '1'; b_g <= '1';
				when S_YB =>
					a_r <= '1'; b_y <= '1';
				when S_PED =>
					a_r <= '1'; b_r <= '1';
				when S_FLASH =>
					a_y <= blink_q;	-- 黄 = 红+绿同亮，顶层拆通道
					b_y <= blink_q;
			end case;
			if state = S_FLASH then
				dash_r <= '1';
			else
				dash_r <= '0';
			end if;
		end if;
	end process outp_proc;

	-- 输出连线
	cnt_a <= rem_a;
	cnt_b <= rem_b;
	dash  <= dash_r;
	dp1   <= sw1_s1;	-- DP 恒为模式原码指示（含黄闪/复位期间）
	dp2   <= sw2_s1;

end architecture rtl;
