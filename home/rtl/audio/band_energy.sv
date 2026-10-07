`timescale 1ns/1ps
/*
 *  band_energy.sv -- adds the FFT's |X_k|^2 stream into NBands band sums (Mel-spaced or equal bands).
 *
 *  Input:  mag, mag_valid -- one bin per clock, 1024 clocks per frame, in BIT-REVERSED order (as the FFT
 *          delivers them). i counts the clocks; k = bit-reverse(i) is the bin's frequency index
 *          (frequency = k * 12000 / 1024 Hz). Only k < 512 carries information (k >= 512 mirrors it).
 *  Output: at the end of each frame, band_sum[0..NBands-1] and a one-clock band_valid.
 *
 *  Which band(s) a bin feeds, and by how much, comes from the table mel_map.svh (written by
 *  gen_mel_map.py, nothing is hard-coded here):
 *      rise = mag * weight >> MEL_WBITS     goes to band  seg      (the rising slope of a triangle)
 *      mag - rise                           goes to band  seg - 1  (the falling slope of its neighbour)
 *  so one bin feeds at most two neighbouring bands, with one multiplier, and no energy is lost.
 *  Equal bands and rectangular Mel bands are the same table with weight = 0.
 *  To change the bands, regenerate mel_map.svh. This file does not change.
 *
 *  Widths: band_sum needs W + MEL_ACC_EXTRA bits (BAND_W). The bench checks for overflow.
 */
module band_energy #(
    parameter int NSamples = 1024,
    parameter int W        = 33,        // width of mag
    parameter int NBands   = 24,        // must equal MEL_NBANDS in mel_map.svh
    parameter int BAND_W   = W + 7,     // band sum width: W + MEL_ACC_EXTRA (7 for the 24 Mel bands)
    parameter int NBits    = $clog2(NSamples)
) (
    input  logic                         clk,
    input  logic                         reset,
    input  logic [W-1:0]                 mag,
    input  logic                         mag_valid,
    output logic                         band_valid,
    output logic [NBands-1:0][BAND_W-1:0]  band_sum
);
    `include "mel_map.svh"       // MEL_NBANDS, MEL_WBITS, MEL_SEG_W, MEL_ENTRY_W, MEL_ACC_EXTRA, MEL_ROM[0:511]

    // synthesis translate_off
    initial begin
        if (NBands != MEL_NBANDS)        $fatal(1, "band_energy: NBands=%0d but mel_map.svh has %0d bands", NBands, MEL_NBANDS);
        if (BAND_W < W + MEL_ACC_EXTRA)    $fatal(1, "band_energy: BAND_W=%0d is too small, need %0d", BAND_W, W + MEL_ACC_EXTRA);
    end
    // synthesis translate_on

    // ---- which bin is this? (same counter and bit-reversal as fft_find_peak) ----
    logic [NBits-1:0] i = 0, k;
    always_comb for (integer j = 0; j < NBits; j = j + 1) k[j] = i[NBits-1-j];

    // ---- look the bin up in the table ----
    logic [MEL_ENTRY_W-1:0] entry;
    logic                   in_band;     // 0: this bin is outside every band (ignored)
    logic [MEL_SEG_W-1:0]   seg;         // the band that gets the 'rise' share; seg-1 gets the rest
    logic [MEL_WBITS-1:0]   weight;      // rise share as a fraction: weight / 2^MEL_WBITS
    assign entry = MEL_ROM[k[NBits-2:0]];                // k = 0..511
    assign {in_band, seg, weight} = entry;

    // ---- split mag between the two bands ----
    logic [W+MEL_WBITS-1:0] product;
    logic [W-1:0]           rise_share, fall_share;

    assign product    = mag * weight;
    assign rise_share = product[MEL_WBITS +: W];         // floor(mag * weight / 2^MEL_WBITS)
    assign fall_share = mag - rise_share;                // the rest: nothing is lost

    logic [NBands-1:0][BAND_W-1:0] acc = '0;               // running sums, one per band

    always_ff @(posedge clk) begin
        band_valid <= 1'b0;
        if (reset || !mag_valid) begin
            i   <= 0;
            acc <= '0;
        end else begin
            if (!k[NBits-1] && in_band) begin            // k < 512 and inside the bands
                if (seg < MEL_SEG_W'(NBands)) 
                    acc[seg] <= acc[seg] + BAND_W'(rise_share);
                if (seg != '0)  
                    acc[seg - 1'b1] <= acc[seg - 1'b1] + BAND_W'(fall_share);
            end

            if (i == NBits'(NSamples-1)) begin
                band_valid <= 1'b1;
                band_sum   <= acc;                       // k = 1023 is in the ignored half, so acc is complete
                acc        <= '0;
                i          <= 0;
            end else begin
                i <= i + 1;
            end
        end
    end
endmodule