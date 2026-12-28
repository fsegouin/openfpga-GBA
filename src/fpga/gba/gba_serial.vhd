library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

use work.pProc_bus_gba.all;
use work.pReg_gba_serial.all;

-- Serial registers of a GBA with nothing in the link port. The inputs are
-- pulled up, so only an internal-clock Normal transfer can complete.
entity gba_serial is
   port
   (
      clk1x             : in    std_logic;
      gb_bus            : in    proc_bus_gb_type;
      wired_out         : out   std_logic_vector(proc_buswidth-1 downto 0);
      wired_done        : out   std_logic;

      ce                : in    std_logic;
      -- A state load replays the registers without starting a transfer.
      serial_abort      : in    std_logic := '0';

      IRP_Serial        : out   std_logic := '0'
   );
end entity;

architecture arch of gba_serial is

   type serial_mode_type is (
      SERIAL_NORMAL_8,
      SERIAL_NORMAL_32,
      SERIAL_MULTI,
      SERIAL_UART,
      SERIAL_GPIO,
      SERIAL_JOYBUS
   );

   -- RCNT overrides SIOCNT when its top two bits select GPIO or JoyBus.
   function decode_mode(
      rcnt_mode : std_logic_vector(1 downto 0);
      sio_mode  : std_logic_vector(1 downto 0))
      return serial_mode_type is
   begin
      if rcnt_mode = "10" then return SERIAL_GPIO; end if;
      if rcnt_mode = "11" then return SERIAL_JOYBUS; end if;
      case sio_mode is
         when "00"   => return SERIAL_NORMAL_8;
         when "01"   => return SERIAL_NORMAL_32;
         when "10"   => return SERIAL_MULTI;
         when others => return SERIAL_UART;
      end case;
   end function;

   signal REG_SIOCNT_SEND   : std_logic_vector(31 downto 0) := (others => '0');
   signal REG_SIOCNT        : std_logic_vector(15 downto 0);
   signal REG_RCNT          : std_logic_vector(15 downto 0) := (others => '0');
   signal REG_SIODATA32     : std_logic_vector(31 downto 0) := (others => '0');
   signal REG_SIODATA8      : std_logic_vector(15 downto 0) := (others => '0');
   signal REG_SIOMLT_SEND   : std_logic_vector(15 downto 0) := (others => '0');
   signal joy_irq_enable    : std_logic := '0';
   signal joy_status_flags  : std_logic_vector(1 downto 0) := (others => '0');
   signal joy_tx_pending    : std_logic := '0';

   signal SIOCNT_READBACK   : std_logic_vector(15 downto 0);
   signal SIO12A_READBACK   : std_logic_vector(15 downto 0);
   signal RCNT_READBACK     : std_logic_vector(15 downto 0);
   signal JOYCNT_READBACK   : std_logic_vector(15 downto 0);
   signal JOYSTAT_READBACK  : std_logic_vector(15 downto 0);

   signal SIOCNT_writeValue : std_logic_vector(31 downto 0);
   signal SIOCNT_writeTo    : std_logic;
   signal RCNT_writeValue   : std_logic_vector(15 downto 0);
   signal SIODATA32_writeTo : std_logic;
   signal JOYCNT_writeTo    : std_logic;
   signal JOY_TRANS_writeTo : std_logic;
   signal JOYSTAT_writeTo   : std_logic;

   signal serial_mode       : serial_mode_type;
   signal serial_mode_next  : serial_mode_type;

   signal busy              : std_logic := '0';
   signal clocking          : std_logic := '0';
   signal ticks_left        : unsigned(11 downto 0) := (others => '0');
   signal normal_sc         : std_logic;
   signal irq_delay         : std_logic_vector(1 downto 0) := (others => '0');

   type t_reg_wired_or is array(0 to 7) of std_logic_vector(31 downto 0);
   signal reg_wired_or   : t_reg_wired_or;
   signal reg_wired_done : unsigned(0 to 7);

begin

   process (all)
      variable result : std_logic_vector(31 downto 0);
   begin
      result := (others => '0');
      for i in reg_wired_or'range loop
         result := result or reg_wired_or(i);
      end loop;
      wired_out <= result;
   end process;
   wired_done <= '0' when reg_wired_done = 0 else '1';

   -- The bus is word-aligned, so each halfword alias is a lane of its word.
   iSIODATA32   : entity work.eProcReg_gba generic map (SIODATA32  ) port map  (clk1x, gb_bus, reg_wired_or(0), reg_wired_done(0), REG_SIODATA32, writeTo => SIODATA32_writeTo);
   -- Only a multiplayer frame fills slots 2 and 3.
   iSIOMULTI23  : entity work.eProcReg_gba generic map (SIOMULTI23 ) port map  (clk1x, gb_bus, reg_wired_or(1), reg_wired_done(1), x"00000000");
   iSIOCNT_SEND : entity work.eProcReg_gba generic map (SIOCNT_SEND) port map  (clk1x, gb_bus, reg_wired_or(2), reg_wired_done(2), SIO12A_READBACK & SIOCNT_READBACK, REG_SIOCNT_SEND, writeValue => SIOCNT_writeValue, writeTo => SIOCNT_writeTo);
   iRCNT        : entity work.eProcReg_gba generic map (RCNT       ) port map  (clk1x, gb_bus, reg_wired_or(3), reg_wired_done(3), RCNT_READBACK, REG_RCNT, writeValue => RCNT_writeValue);
   iJOYCNT      : entity work.eProcReg_gba generic map (JOYCNT     ) port map  (clk1x, gb_bus, reg_wired_or(4), reg_wired_done(4), JOYCNT_READBACK, writeTo => JOYCNT_writeTo);
   iJOY_RECV    : entity work.eProcReg_gba generic map (JOY_RECV   ) port map  (clk1x, gb_bus, reg_wired_or(5), reg_wired_done(5), x"00000000");
   iJOY_TRANS   : entity work.eProcReg_gba generic map (JOY_TRANS  ) port map  (clk1x, gb_bus, reg_wired_or(6), reg_wired_done(6), x"00000000", writeTo => JOY_TRANS_writeTo);
   iJOYSTAT     : entity work.eProcReg_gba generic map (JOYSTAT    ) port map  (clk1x, gb_bus, reg_wired_or(7), reg_wired_done(7), JOYSTAT_READBACK, writeTo => JOYSTAT_writeTo);

   REG_SIOCNT <= REG_SIOCNT_SEND(15 downto 0);

   -- The write values equal the registers when there is no write.
   serial_mode      <= decode_mode(REG_RCNT(15 downto 14), REG_SIOCNT(13 downto 12));
   serial_mode_next <= decode_mode(RCNT_writeValue(15 downto 14), SIOCNT_writeValue(13 downto 12));

   SIOCNT_READBACK <=
      -- Multi-player: SD ready and SI high (child), no ID and no error.
      '0' & REG_SIOCNT(14 downto 8) & busy & "00011" & REG_SIOCNT(1 downto 0)
      when serial_mode = SERIAL_MULTI else
      '0' & REG_SIOCNT(14 downto 8) & busy & "000" & REG_SIOCNT(3) & '1' & REG_SIOCNT(1 downto 0)
      when serial_mode = SERIAL_NORMAL_8 or serial_mode = SERIAL_NORMAL_32 else
      '0' & REG_SIOCNT(14 downto 8) & REG_SIOCNT(7) & "000" & REG_SIOCNT(3) & '1' & REG_SIOCNT(1 downto 0)
      when serial_mode = SERIAL_GPIO or serial_mode = SERIAL_JOYBUS else
      '0' & REG_SIOCNT(14 downto 7) & "010" & REG_SIOCNT(3 downto 0);

   SIO12A_READBACK <= REG_SIOMLT_SEND when serial_mode = SERIAL_MULTI else
                      x"0000" when serial_mode = SERIAL_UART else
                      REG_SIODATA8;

   normal_sc <= '1' when clocking = '0' else
                not ticks_left(2) when REG_SIOCNT(1) = '1' else
                not ticks_left(5);

   -- Pin levels SO, SI, SD, SC. GPIO outputs read back their own value.
   RCNT_READBACK(15 downto 4) <= REG_RCNT(15 downto 14) & "00000" & REG_RCNT(8 downto 4);
   RCNT_READBACK(3 downto 0) <=
      "1111" when serial_mode = SERIAL_MULTI else
      REG_RCNT(3 downto 0) or not REG_RCNT(7 downto 4) when serial_mode = SERIAL_GPIO else
      "1100" when serial_mode = SERIAL_JOYBUS else
      "11" & not REG_SIOCNT(11) & '1' when serial_mode = SERIAL_UART else
      REG_SIOCNT(3) & "10" & normal_sc;

   JOYCNT_READBACK  <= "000000000" & joy_irq_enable & "000000";
   JOYSTAT_READBACK <= "0000000000" & joy_status_flags & joy_tx_pending & "000";

   process (clk1x)
   begin
      if rising_edge(clk1x) then

         irq_delay  <= irq_delay(0) & '0';
         IRP_Serial <= irq_delay(1);

         -- Every received bit is high.
         if (clocking = '1' and ce = '1') then
            ticks_left <= ticks_left - 1;
            if (ticks_left = 0) then
               clocking <= '0';
               busy     <= '0';
               if (serial_mode = SERIAL_NORMAL_32) then
                  REG_SIODATA32 <= (others => '1');
               else
                  REG_SIODATA8(7 downto 0) <= (others => '1');
               end if;
               irq_delay(0) <= REG_SIOCNT(14);
            end if;
         end if;

         if (serial_mode_next /= serial_mode) then
            busy     <= '0';
            clocking <= '0';
         end if;

         if (SIOCNT_writeTo = '1' and gb_bus.bEna(0) = '1') then
            if (SIOCNT_writeValue(7) = '0') then
               busy     <= '0';
               clocking <= '0';
            elsif (serial_mode_next = SERIAL_NORMAL_8 or serial_mode_next = SERIAL_NORMAL_32) then
               -- An external clock never comes, but software can still take
               -- over an armed transfer by switching to the internal clock.
               if (clocking = '0' or serial_mode_next /= serial_mode) then
                  busy       <= '1';
                  clocking   <= SIOCNT_writeValue(0);
                  -- Bits times 8 or 64 cycles, plus two to the first edge.
                  ticks_left <= to_unsigned(1, 12);
                  if (SIOCNT_writeValue(12) = '1') then
                     if (SIOCNT_writeValue(1) = '1') then ticks_left(8) <= '1'; else ticks_left(11) <= '1'; end if;
                  else
                     if (SIOCNT_writeValue(1) = '1') then ticks_left(6) <= '1'; else ticks_left(9) <= '1'; end if;
                  end if;
               end if;
            elsif (serial_mode_next = SERIAL_MULTI) then
               -- Without a parent the start request only stays readable.
               busy <= '1';
            end if;
         end if;

         for i in 0 to 3 loop
            if (SIODATA32_writeTo = '1' and gb_bus.bEna(i) = '1' and serial_mode = SERIAL_NORMAL_32) then
               REG_SIODATA32(i * 8 + 7 downto i * 8) <= gb_bus.Din(i * 8 + 7 downto i * 8);
            end if;
         end loop;

         for i in 0 to 1 loop
            if (SIOCNT_writeTo = '1' and gb_bus.bEna(i + 2) = '1') then
               if (serial_mode_next = SERIAL_MULTI) then
                  REG_SIOMLT_SEND(i * 8 + 7 downto i * 8) <= gb_bus.Din(i * 8 + 23 downto i * 8 + 16);
               else
                  REG_SIODATA8(i * 8 + 7 downto i * 8) <= gb_bus.Din(i * 8 + 23 downto i * 8 + 16);
               end if;
            end if;
         end loop;

         if (JOYCNT_writeTo = '1' and gb_bus.bEna(0) = '1') then
            joy_irq_enable <= gb_bus.Din(6);
         end if;
         if (JOYSTAT_writeTo = '1' and gb_bus.bEna(0) = '1') then
            joy_status_flags <= gb_bus.Din(5 downto 4);
         end if;
         -- No host ever reads the word, so it stays pending.
         if (JOY_TRANS_writeTo = '1' and
             (gb_bus.bEna(1 downto 0) = "11" or gb_bus.bEna(3 downto 2) = "11")) then
            joy_tx_pending <= '1';
         end if;

         if (gb_bus.rst = '1' or serial_abort = '1') then
            busy             <= '0';
            clocking         <= '0';
            irq_delay        <= (others => '0');
            IRP_Serial       <= '0';
            REG_SIODATA32    <= (others => '0');
            REG_SIODATA8     <= (others => '0');
            REG_SIOMLT_SEND  <= (others => '0');
            joy_irq_enable   <= '0';
            joy_status_flags <= (others => '0');
            joy_tx_pending   <= '0';
         end if;
      end if;
   end process;

end architecture;
