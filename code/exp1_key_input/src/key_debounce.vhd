library ieee;
use ieee.std_logic_1164.all;

entity key_debounce is
	generic (
		WIDTH            : positive;
		STABLE_INTERVALS : positive
	);
	port (
		clk          : in  std_logic;
		sample_en    : in  std_logic;
		sample_value : in  std_logic_vector(WIDTH - 1 downto 0);
		stable_value : out std_logic_vector(WIDTH - 1 downto 0);
		changed      : out std_logic := '0'
	);
end entity;

architecture rtl of key_debounce is
	signal accepted  : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
	signal candidate : std_logic_vector(WIDTH - 1 downto 0) := (others => '0');
	signal intervals : natural range 0 to STABLE_INTERVALS - 1 := 0;
begin
	stable_value <= accepted;

	process (clk)
	begin
		if rising_edge(clk) then
			changed <= '0';
			if sample_en = '1' then
				candidate <= sample_value;
				if sample_value = accepted or sample_value /= candidate then
					intervals <= 0;
				elsif intervals = STABLE_INTERVALS - 1 then
					accepted <= sample_value;
					changed <= '1';
					intervals <= 0;
				else
					intervals <= intervals + 1;
				end if;
			end if;
		end if;
	end process;
end architecture;
