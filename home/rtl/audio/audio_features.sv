`timescale 1ns/1ps
/*
 *  audio_features.sv -- the feature block: FFT magnitude-squared stream in, classifier feature vector out.
 *
 *      mag, mag_valid --> band_energy (24 Mel band sums) --> normalise_log (log2 - mean, offset) --> feature
 *
 *  Everything runs on the FFT clock. feature / feature_valid go straight to the classifier
 *  (D = NBands, FW = 16). busy is high while normalise_log is working (handy in SignalTap).
 *  BAND_W of normalise_log is tied to BAND_W here so the two cannot disagree.
 */
module audio_features #(
    parameter int NSamples = 1024,
    parameter int W        = 33,        // width of mag
    parameter int NBands   = 24,        // must equal MEL_NBANDS in mel_map.svh
    parameter int BAND_W     = W + 7,     // band sum width (MEL_ACC_EXTRA = 7 for the 24 Mel bands)
    parameter int FW       = 16,        // feature width: the classifier's FW
    parameter int LOG_FRAC = 8          // fraction bits of the log2 features
) (
    input  logic                       clk,
    input  logic                       reset,
    input  logic [W-1:0]               mag,
    input  logic                       mag_valid,
    output logic                       busy,
    output logic [NBands-1:0][FW-1:0]  feature,
    output logic                       feature_valid
);
    logic                        band_valid;
    logic [NBands-1:0][BAND_W-1:0] band_sum;

    band_energy #(.NSamples(NSamples), .W(W), .NBands(NBands), .BAND_W(BAND_W)) u_band_energy (
        .clk(clk), .reset(reset), .mag(mag), .mag_valid(mag_valid),
        .band_valid(band_valid), .band_sum(band_sum)
    );

    normalise_log #(.NBands(NBands), .BAND_W(BAND_W), .FW(FW), .LOG_FRAC(LOG_FRAC)) u_normalise_log (
        .clk(clk), .reset(reset), .band_sum(band_sum), .band_valid(band_valid),
        .busy(busy), .feature(feature), .feature_valid(feature_valid)
    );
endmodule