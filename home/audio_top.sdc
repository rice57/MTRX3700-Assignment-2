# audio_top.sdc -- timing constraints for the audio-only bring-up project (Task 6).

# The DE1-SoC's 50 MHz oscillator; it only feeds the two PLLs.
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]

# BCLK comes from the WM8731 (master mode): XCK / 6 = 3.072 MHz.
create_clock -name AUD_BCLK -period 325.520 [get_ports AUD_BCLK]

# The two PLL outputs. These are Lesson 3's ALTPLL wizard files, which Quartus implements on a generic Cyclone V
# PLL; derive_pll_clocks does not find them, so the clocks are put on the PLL output nets, with the net names
# Quartus 18.1 produced for the Ed pitch-detect project (same files, same instance names adc_pll_u / i2c_pll_u).
#   adc_pll: 50 MHz x 1152 / 3125 = 18.432 MHz -> fft_clk and AUD_XCK
#   i2c_pll: 50 MHz / 2500        = 20 kHz      -> i2c_clk
create_clock -name fft_clk -period 54.253   [get_nets {adc_pll_u|altpll_component|auto_generated|wire_generic_pll1_outclk}]
# i2c_clk is CLOCK_50 / 2500 from a counter in audio_top (i2c_pll could only make 1.17 MHz).
create_generated_clock -name i2c_clk -source [get_ports CLOCK_50] -divide_by 2500 [get_registers {i2c_clk_r}]

derive_clock_uncertainty

# BCLK and fft_clk have no fixed phase relationship (BCLK comes back from the codec through a pin), and every path
# between them goes through a crossing (dual-clock FIFO, synchronisers, cdc_latch handshake). So do not time them
# against each other.
set_clock_groups -asynchronous -group {AUD_BCLK} -group {fft_clk}

# Human inputs and visual outputs have no setup/hold relationship to any clock:
set_false_path -from [get_ports {KEY[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
# The codec changes ADCDAT/ADCLRCK on BCLK's falling edge and mic_load samples on the rising edge, half a BCLK
# period (163 ns) later; I2C runs at 20 kHz. None of these is a timing risk, so they are not constrained:
set_false_path -from [get_ports {AUD_ADCDAT AUD_ADCLRCK}]
set_false_path -to   [get_ports {FPGA_I2C_SCLK FPGA_I2C_SDAT}]
set_false_path -from [get_ports {FPGA_I2C_SDAT}]
# DEBUG (temporary): the I2C monitor in audio_top samples the bus pins asynchronously.
set_false_path -to [get_registers {dbg_scl_s[0] dbg_sda_s[0]}]
