-- ============================================================================
-- matrix_keypad : 底板 4x4 矩阵键盘扫描（16 键 -> 音符 1..16）
--
-- 硬件（底板 V2.2 原理图 + 探针 C 板上实测，2026-11-30）：
--   行线 ROW1-4 = N8/P8/N7/P7（DIP40 19/18/17/16，GPIO15-12），FPGA 输出驱动，
--   轮转拉低（板上实测：驱动某行线时该行 4 键可检测）
--   列线 COL1-4 = L3/N5/P6/N6（DIP40 12-15，GPIO08-11），1K 上拉到 3.3V，
--   选中行上有键按下时对应列线被拉低（实测列序：每行第一个键 -> COL1）
--
-- 注意：V2.1 文档（手册表格与原理图符号）的行序/驱动方向与本板不符，
--   以本文件注释（探针 C 实测）为准，详见 DESIGN.md 第 7 节。
--
-- 时序：自由轮转扫描——相位每时钟推进（整轮 4 时钟），每时钟把当前列
--   采样写入键图对应 4 位；整轮完成且与上一轮键图一致才更新稳定键态
--   （换键瞬间的混合轮次不可能连续两轮相同，无瞬态错音）。
--   所有寄存器每时钟无条件更新（稳定键态除外），避免综合器插入
--   时钟使能导致板上逻辑冻结（首版踩坑）。
--
-- 钢琴语义：按住发声、松开停；多键同按取编号最小（音最低）的键。
--   同一行两个不同列的键同时按下会使列驱动竞争（矩阵硬件固有限制）。
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;

entity matrix_keypad is
	generic (
		CLK_FREQ_HZ : integer := 12_000_000
	);
	port (
		clk     : in  std_logic;
		row     : out std_logic_vector(1 to 4);	-- 行驱动，轮转拉低
		col     : in  std_logic_vector(1 to 4);	-- 列读取，'0' = 选中行有键
		note    : out integer range 0 to 16;	-- 稳定键态中编号最小的音符，0 = 无键
		pressed : out std_logic					-- '1' = 有键按住
	);
end entity matrix_keypad;

architecture rtl of matrix_keypad is

	signal phase      : integer range 0 to 3 := 0;	-- 当前扫描行 - 1
	signal key_vec    : std_logic_vector(0 to 15);	-- 本轮键图，bit n-1 = K(n)
	signal key_prev   : std_logic_vector(0 to 15);	-- 上一整轮键图
	signal key_stable : std_logic_vector(0 to 15) := (others => '0');

begin

	-- 行驱动：当前相位对应行拉低，其余行高（每时钟轮转）
	row_gen : process (phase)
	begin
		for j in 1 to 4 loop
			if phase = j - 1 then
				row(j) <= '0';
			else
				row(j) <= '1';
			end if;
		end loop;
	end process row_gen;

	-- 每时钟：把 4 根列线的当前电平写入本相位对应的 4 个键位。
	-- phase 与 row 驱动同源（上一时钟值），采样与键位下标一致。
	scan_proc : process (clk)
		variable v : std_logic_vector(0 to 15);
	begin
		if rising_edge(clk) then
			v := key_vec;
			for r in 1 to 4 loop
				if col(r) = '0' then
					v(phase * 4 + r - 1) := '1';
				else
					v(phase * 4 + r - 1) := '0';
				end if;
			end loop;
			key_vec <= v;

			if phase = 3 then
				-- 一整轮完成：本轮与上一轮一致才更新稳定键态
				if v = key_prev then
					key_stable <= v;
				end if;
				key_prev <= v;
				phase    <= 0;
			else
				phase <= phase + 1;
			end if;
		end if;
	end process scan_proc;

	-- 稳定键图 -> 编号最小的音符（钢琴最低音优先）
	decode_proc : process (key_stable)
		variable n : integer range 0 to 16;
	begin
		n := 0;
		for i in 0 to 15 loop
			if n = 0 and key_stable(i) = '1' then
				n := i + 1;
			end if;
		end loop;
		note <= n;
		if n /= 0 then
			pressed <= '1';
		else
			pressed <= '0';
		end if;
	end process decode_proc;

end architecture rtl;
