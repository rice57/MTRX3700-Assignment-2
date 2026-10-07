`timescale 1ps/1ps
// altpll -- behavioural simulation model of Quartus' ALTPLL megafunction, for Verilator / ModelSim runs without
// the Altera simulation libraries. Only what adc_pll.v and i2c_pll.v (the Lesson 3 wizard files) use:
// clk[0] is a clock of period  inclk0_input_frequency (a period in ps, despite the name) x clk0_divide_by /
// clk0_multiply_by,  so the real PLL settings are what gets simulated (adc_pll: 50 MHz x 1152 / 3125 = 18.432 MHz;
// i2c_pll: 50 MHz / 2500 = 20 kHz). locked rises 2 us after time 0. Phase, duty and the unused ports are ignored.
// Simulation only: Quartus uses its own ALTPLL (this file is not in any .qsf).
module altpll #(
    parameter inclk0_input_frequency = 20000,
    parameter clk0_divide_by = 1,
    parameter clk0_multiply_by = 1,
    parameter bandwidth_type = "",
    parameter clk0_duty_cycle = "",
    parameter clk0_phase_shift = "",
    parameter compensate_clock = "",
    parameter intended_device_family = "",
    parameter lpm_hint = "",
    parameter lpm_type = "",
    parameter operation_mode = "",
    parameter pll_type = "",
    parameter port_activeclock = "",
    parameter port_areset = "",
    parameter port_clkbad0 = "",
    parameter port_clkbad1 = "",
    parameter port_clkloss = "",
    parameter port_clkswitch = "",
    parameter port_configupdate = "",
    parameter port_fbin = "",
    parameter port_inclk0 = "",
    parameter port_inclk1 = "",
    parameter port_locked = "",
    parameter port_pfdena = "",
    parameter port_phasecounterselect = "",
    parameter port_phasedone = "",
    parameter port_phasestep = "",
    parameter port_phaseupdown = "",
    parameter port_pllena = "",
    parameter port_scanaclr = "",
    parameter port_scanclk = "",
    parameter port_scanclkena = "",
    parameter port_scandata = "",
    parameter port_scandataout = "",
    parameter port_scandone = "",
    parameter port_scanread = "",
    parameter port_scanwrite = "",
    parameter port_clk0 = "",
    parameter port_clk1 = "",
    parameter port_clk2 = "",
    parameter port_clk3 = "",
    parameter port_clk4 = "",
    parameter port_clk5 = "",
    parameter port_clkena0 = "",
    parameter port_clkena1 = "",
    parameter port_clkena2 = "",
    parameter port_clkena3 = "",
    parameter port_clkena4 = "",
    parameter port_clkena5 = "",
    parameter port_extclk0 = "",
    parameter port_extclk1 = "",
    parameter port_extclk2 = "",
    parameter port_extclk3 = "",
    parameter self_reset_on_loss_lock = "",
    parameter width_clock = ""
) (
    input  wire        areset,
    input  wire [1:0]  inclk,
    output wire [4:0]  clk,
    output wire        locked,
    output wire        activeclock,
    output wire [1:0]  clkbad,
    input  wire [5:0]  clkena,
    output wire        clkloss,
    input  wire        clkswitch,
    input  wire        configupdate,
    output wire        enable0,
    output wire        enable1,
    output wire [3:0]  extclk,
    input  wire [3:0]  extclkena,
    input  wire        fbin,
    output wire        fbmimicbidir,
    output wire        fbout,
    output wire        fref,
    output wire        icdrclk,
    input  wire        pfdena,
    input  wire [3:0]  phasecounterselect,
    output wire        phasedone,
    input  wire        phasestep,
    input  wire        phaseupdown,
    input  wire        pllena,
    input  wire        scanaclr,
    input  wire        scanclk,
    input  wire        scanclkena,
    input  wire        scandata,
    output wire        scandataout,
    output wire        scandone,
    input  wire        scanread,
    input  wire        scanwrite,
    output wire        sclkout0,
    output wire        sclkout1,
    output wire        vcooverrange,
    output wire        vcounderrange
);
    localparam real HALF_PERIOD = (1.0 * inclk0_input_frequency * clk0_divide_by / clk0_multiply_by) / 2.0;

    reg clk0 = 1'b0;
    always #(HALF_PERIOD) clk0 = ~clk0;
    reg locked_r = 1'b0;
    initial begin
        #2000000;                      // 2 us
        locked_r = 1'b1;
    end

    assign clk    = {4'b0000, clk0};
    assign locked = locked_r;
    assign {activeclock, clkbad, clkloss, enable0, enable1, extclk, fbmimicbidir, fbout, fref, icdrclk} = '0;
    assign {phasedone, scandataout, scandone, sclkout0, sclkout1, vcooverrange, vcounderrange} = '0;

    wire unused = &{1'b0, areset, inclk, clkena, clkswitch, configupdate, extclkena, fbin, pfdena, phasecounterselect,
                    phasestep, phaseupdown, pllena, scanaclr, scanclk, scanclkena, scandata, scanread, scanwrite};
endmodule
