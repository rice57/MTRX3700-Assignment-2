`timescale 1ns/1ps
/*
 *  key_finder.sv - find the piano keys in the stored picture, all in one clock
 *  domain. From MP2 barcode_reader 
 *      image ROM -> raster_source -+-> edge_1d --+
 *                                  |             +-(use_sobel)-> col_profile -> profile_norm -> peak_hyst
 *                                  +-> sobel ----+                                   -> list -> lane_extract
 *
 *  R-V3: the profile is divided by its maximum (profile_norm), then peak_hyst keeps one boundary per
 *  run of columns above thr_lo whose maximum passes thr_hi (non-maximum suppression + hysteresis).
 *  Both thresholds are fractions of the tallest column (0..255 = 0..1), so one setting reads both
 *  pictures. The thresholds are latched when the walk starts and published with the result, so the
 *  display can draw exactly the thresholds that produced the boundaries it shows.
 *
 *  It sweeps the picture continuously (W*H clocks, then GAP clocks of pause) and after each sweep
 *  publishes the boundary list, its length, and the NL lanes. `result_valid` pulses when a new
 *  result is ready; the outputs then hold still until the next pulse, which is what cdc_latch needs
 *  to carry them into the pixel clock domain.
 *
 *  Both detectors run all the time; `use_sobel` (SW5, already synchronised to clk) only picks which
 *  stream reaches the profile. Both report the column of the edge in their out_x (Sobel carries the
 *  centre coordinate through its one-row, one-column delay), so the boundary positions need no
 *  correction for the detector's latency. Sobel outputs interior columns 1..W-2 only, so the profile
 *  is complete at column W-2 (X_LAST). The 1-D detector's column W-1 is dropped so both detectors
 *  write exactly the same columns: col_profile's frame tag is one bit, so a column that is skipped
 *  for two sweeps would read an old sum again (after a 1-D -> Sobel switch, column W-1 would show a
 *  stale 1-D value on every second sweep).
 *
 *  key_extent watches the same picture stream and records, for every column, the bright run through
 *  row YREF (the key's shape); it is copied out after each sweep on ext_* for the key-shaped masks.
 *
 *  Rows Y0..Y1 are the band below the black keys: there only the white-key gaps are vertical edges.
 *  For the two supplied pictures stretched to 320x240 that band is about rows 148..211, so the
 *  default 155..205 sits inside it for both.
 */
module key_finder #(
    parameter int W    = 320,
    parameter int H    = 240,
    parameter int NMAX = 32,      // longest boundary list
    parameter int NL   = 4,       // lanes
    parameter int K0   = 1,       // boundary where lane 0 starts (see lane_extract)
    parameter int Y0   = 155,     // rows summed into the profile
    parameter int Y1   = 205,
    parameter int GAP  = 2048,    // clocks between sweeps
    parameter int YREF = (3 * H) / 4,   // key_extent: reference row across the white keys (180)
    parameter int DARK = 128            // key_extent: grey below this is not a key
) (
    input  logic                       clk,
    input  logic                       reset,
    // the picture: one read port of the image ROM (address out, pixel back one clock later)
    output logic [$clog2(W*H)-1:0]     rom_addr,
    input  logic [7:0]                 rom_q,
    input  logic                       use_sobel,     // 0: 1-D difference, 1: Sobel |Gx|
    input  logic [7:0]                 thr_lo,        // run threshold (fraction of the maximum, /255)
    input  logic [7:0]                 thr_hi,        // accept threshold
    input  logic [$clog2(W)-1:0]       min_gap,       // minimum spacing between boundaries
    output logic                       result_valid,  // pulse: the outputs below are new
    output logic [$clog2(NMAX):0]      edge_count,
    output logic [NMAX*$clog2(W)-1:0]  edge_list,     // packed positions, entry 0 in the low bits
    output logic                       lanes_valid,
    output logic [NL*$clog2(W)-1:0]    lane_x0,       // packed, lane 0 in the low bits
    output logic [NL*$clog2(W)-1:0]    lane_x1,
    output logic [7:0]                 res_thr_lo,    // the thresholds this result was found with
    output logic [7:0]                 res_thr_hi,
    output logic [19:0]                prof_max,      // the raw profile maximum of this result
    // the normalised profile, for the profile view (written in this clock, read in the pixel clock)
    output logic                       prof_wr,
    output logic [$clog2(W)-1:0]       prof_wr_x,
    output logic [7:0]                 prof_wr_val,
    // the selected edge stream (the one the profile sums), for the edge-map view (view 1)
    output logic                       edge_valid,
    output logic [11:0]                edge_val,
    output logic [$clog2(W)-1:0]       edge_x,
    output logic [$clog2(H)-1:0]       edge_y,
    // the key extents (key_extent), one column per clock after each sweep, for the key-shaped masks
    output logic                       ext_wr,
    output logic [$clog2(W)-1:0]       ext_x,
    output logic [$clog2(H+1)-1:0]     ext_top,
    output logic [$clog2(H+1)-1:0]     ext_bot
);
    localparam int XW = $clog2(W), YW = $clog2(H);

    // ---- picture sweep ----
    logic frame_start, px_valid; logic [7:0] px; logic [XW-1:0] px_x; logic [YW-1:0] px_y;
    raster_source #(.W(W), .H(H), .GAP(GAP)) u_src (.clk, .reset, .rom_addr, .rom_q, .frame_start,
        .out_valid(px_valid), .out_pixel(px), .out_x(px_x), .out_y(px_y));

    // ---- the shape of the keys: the bright run through row YREF in every column ----
    key_extent #(.W(W), .H(H), .YREF(YREF), .DARK(DARK)) u_extent (.clk, .reset,
        .in_valid(px_valid), .in_pixel(px), .in_x(px_x), .in_y(px_y),
        .out_wr(ext_wr), .out_x(ext_x), .out_top(ext_top), .out_bot(ext_bot));

    // ---- the two edge detectors ----
    logic d_valid; logic [11:0] d_val; logic [XW-1:0] d_x; logic [YW-1:0] d_y;
    edge_1d #(.W(W), .H(H)) u_1d (.clk, .reset, .in_valid(px_valid), .in_pixel(px), .in_x(px_x), .in_y(px_y),
        .out_valid(d_valid), .out_val(d_val), .out_x(d_x), .out_y(d_y));

    logic s_valid; logic [11:0] s_gx, s_gy; logic [12:0] s_mag; logic [XW-1:0] s_x; logic [YW-1:0] s_y;
    sobel #(.W(W), .H(H)) u_sobel (.clk, .reset, .in_valid(px_valid), .in_pixel(px), .in_x(px_x), .in_y(px_y),
        .out_valid(s_valid), .out_gx(s_gx), .out_gy(s_gy), .out_mag(s_mag), .out_x(s_x), .out_y(s_y));

    // SW5: pick one whole stream (valid, value and coordinates together)
    logic e_valid; logic [11:0] e_val; logic [XW-1:0] e_x; logic [YW-1:0] e_y;
    assign e_valid = use_sobel ? s_valid : (d_valid && d_x != XW'(W-1));   // columns 1..W-2 from both
    assign e_val   = use_sobel ? s_gx    : d_val;      // |Gx|: vertical edges only
    assign e_x     = use_sobel ? s_x     : d_x;
    assign e_y     = use_sobel ? s_y     : d_y;
    assign edge_valid = e_valid;  assign edge_val = e_val;  assign edge_x = e_x;  assign edge_y = e_y;

    // ---- column profile over rows Y0..Y1 ----
    logic prof_done; logic [XW-1:0] prof_rd_x; logic [19:0] prof_rd_val;
    col_profile #(.W(W), .H(H), .VW(12), .AW(20), .Y0(Y0), .Y1(Y1), .X_LAST(W-2)) u_prof (.clk, .reset,
        .in_valid(e_valid), .in_val(e_val), .in_x(e_x), .in_y(e_y), .frame_start,
        .done(prof_done), .rd_x(prof_rd_x), .rd_val(prof_rd_val));

    // ---- divide the profile by its maximum ----
    logic norm_done, norm_busy; logic [19:0] norm_max; logic [24:0] norm_recip;
    logic [XW-1:0] n_rd_x; logic [7:0] n_rd_val;
    profile_norm #(.W(W), .AW(20), .NW(8), .RSH(24), .MIN_MAX(256)) u_norm (.clk, .reset, .start(prof_done),
        .rd_x(prof_rd_x), .rd_val(prof_rd_val), .busy(norm_busy), .done(norm_done), .max_val(norm_max), .recip(norm_recip),
        .nrd_x(n_rd_x), .nrd_val(n_rd_val), .nwr(prof_wr), .nwr_x(prof_wr_x), .nwr_val(prof_wr_val));

    // ---- the thresholds for this walk, held still while it runs ----
    logic [7:0] lo_q, hi_q;
    always_ff @(posedge clk)
        if (reset)          begin lo_q <= thr_lo; hi_q <= thr_hi; end
        else if (norm_done) begin lo_q <= thr_lo; hi_q <= thr_hi; end

    // ---- runs -> boundary list ----
    logic pick_done, pick_busy; logic [$clog2(NMAX):0] count; logic [$clog2(NMAX)-1:0] pk_idx; logic [XW-1:0] pk_pos;
    logic pick_go;
    always_ff @(posedge clk) pick_go <= norm_done & ~reset;          // one clock after the latch
    peak_hyst #(.W(W), .NW(8), .NMAX(NMAX)) u_pick (.clk, .reset, .start(pick_go), .thr_lo(lo_q), .thr_hi(hi_q), .min_gap,
        .rd_x(n_rd_x), .rd_val(n_rd_val), .busy(pick_busy), .done(pick_done), .count, .idx(pk_idx), .pos_of(pk_pos));

    // ---- copy the list out of the picker, then publish it with the lanes ----
    typedef enum logic [1:0] {WAIT, COPY, PUBLISH} st_t;
    st_t st; logic [$clog2(NMAX)-1:0] cp_i;
    logic [NMAX*XW-1:0] list_q;
    assign pk_idx = cp_i;

    logic l_valid; logic [NL*XW-1:0] l_x0, l_x1;
    lane_extract #(.W(W), .NMAX(NMAX), .NL(NL), .K0(K0)) u_lanes (.count, .edge_list(list_q),
        .valid(l_valid), .lane_x0(l_x0), .lane_x1(l_x1));

    always_ff @(posedge clk) begin
        result_valid <= 1'b0;
        if (reset) begin
            st <= WAIT; cp_i <= '0; edge_count <= '0; lanes_valid <= 1'b0;
            res_thr_lo <= '0; res_thr_hi <= '0; prof_max <= '0;
        end else case (st)
            WAIT: if (pick_done) begin cp_i <= '0; st <= COPY; end
            COPY: begin                                       // one entry per clock, NMAX clocks
                list_q[cp_i*XW +: XW] <= (cp_i < count) ? pk_pos : '0;
                if (cp_i == NMAX-1) st <= PUBLISH; else cp_i <= cp_i + 1'b1;
            end
            PUBLISH: begin
                edge_list   <= list_q;  edge_count <= count;
                lanes_valid <= l_valid; lane_x0 <= l_x0; lane_x1 <= l_x1;
                res_thr_lo  <= lo_q;    res_thr_hi <= hi_q; prof_max <= norm_max;
                result_valid <= 1'b1;   st <= WAIT;
            end
            default: st <= WAIT;
        endcase
    end

    // The display's copy of the profile (view 2) is fed by profile_norm: every normalised value is
    // presented once on prof_wr / prof_wr_x / prof_wr_val as it is written (connected above).
endmodule
