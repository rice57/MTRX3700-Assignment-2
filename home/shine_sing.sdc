# shine_sing.sdc -- timing constraints for the A2 top (shine_sing_top).

# The DE1-SoC's 50 MHz oscillator: clk_a (video analysis) and the input of all three PLLs.
create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]

# BCLK comes from the WM8731 (master mode): XCK / 6 = 3.072 MHz.
create_clock -name AUD_BCLK -period 325.520 [get_ports AUD_BCLK]

# derive_pll_clocks makes the PLL output clocks: the 25 MHz pixel clock (u_video_pll) AND the 18.432 MHz fft_clk
# (adc_pll_u, Lesson 3's ALTPLL file on a Cyclone V generic PLL). In this project it finds both, so fft_clk is NOT
# created by hand here (a create_clock on the same node is ignored, Warning 332049, and the clock groups below would
# then not match it). The clocks are referred to by wildcard: *u_video_pll* and adc_pll_u*.
derive_pll_clocks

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
    -group [get_clocks {adc_pll_u*}] \
    -group {i2c_clk}

# Human inputs and visual outputs have no setup/hold relationship to any clock:
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
# The codec changes ADCDAT/ADCLRCK on BCLK's falling edge and mic_load samples on the rising edge, 163 ns later;
# I2C runs at 20 kHz. None of these is a timing risk:
set_false_path -from [get_ports {AUD_ADCDAT AUD_ADCLRCK}]
set_false_path -to   [get_ports {FPGA_I2C_SCLK FPGA_I2C_SDAT}]
set_false_path -from [get_ports {FPGA_I2C_SDAT}]
