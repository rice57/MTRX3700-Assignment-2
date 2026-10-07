# shine_sing.sdc -- timing constraints for the A2 top (shine_sing_top).

# The DE1-SoC's 50 MHz oscillator: clk_a (video analysis) and the input of all three PLLs.
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]

# BCLK comes from the WM8731 (master mode): XCK / 6 = 3.072 MHz.
create_clock -name AUD_BCLK -period 325.520 [get_ports AUD_BCLK]

# video_pll is an Altera PLL: derive_pll_clocks finds it and makes the 25 MHz pixel clock.
derive_pll_clocks

# adc_pll and i2c_pll are Lesson 3's ALTPLL wizard files, which Quartus builds on a generic Cyclone V PLL;
# derive_pll_clocks does not find them, so the clocks go on the PLL output nets (names from the Ed
# pitch-detect build, same files and instance names adc_pll_u / i2c_pll_u). Same as audio_top.sdc.
create_clock -name fft_clk -period 54.253   [get_nets {adc_pll_u|altpll_component|auto_generated|wire_generic_pll1_outclk}]
# i2c_clk: CLOCK_50 / 2500 = 20 kHz from a counter (i2c_clk_div; Cyclone V PLLs cannot go that slow).
create_generated_clock -name i2c_clk -source [get_ports CLOCK_50] -divide_by 2500 [get_registers {*i2c_div_u|clk_out}]

derive_clock_uncertainty

# Every path between these five clocks goes through a crossing (dual-clock FIFO, dual-clock RAMs, synchronisers,
# cdc_latch handshakes, reset_sync), so none is timed against another. The pixel clock is whatever
# derive_pll_clocks named under u_video_pll.
set_clock_groups -asynchronous \
    -group {CLOCK_50} \
    -group [get_clocks {*u_video_pll*}] \
    -group {AUD_BCLK} \
    -group {fft_clk} \
    -group {i2c_clk}

# Human inputs and visual outputs have no setup/hold relationship to any clock:
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
# The codec changes ADCDAT/ADCLRCK on BCLK's falling edge and mic_load samples on the rising edge, 163 ns later;
# I2C runs at 20 kHz. None of these is a timing risk:
set_false_path -from [get_ports {AUD_ADCDAT AUD_ADCLRCK}]
set_false_path -to   [get_ports {FPGA_I2C_SCLK FPGA_I2C_SDAT}]
set_false_path -from [get_ports {FPGA_I2C_SDAT}]
