`timescale 1ns/1ps
/*
 *  tb_i2c_master.sv -- self-checking test of i2c_master on its own (Lesson 3, Task 2.1).
 *
 *  The I2C slave is the WM8731 model's control interface (rtl/sim/wm8731_model.sv): it decodes START, the address
 *  byte, the two data bytes and STOP as the datasheet describes, acknowledges only its own address (0x1A), and
 *  stores each write as register = byte1[7:1], value = {byte1[0], byte2}.
 *
 *  For each write the bench checks:
 *    - write_ready drops after the handshake and stays low for the whole transfer, then comes back,
 *    - the model received exactly one more write, into the right register, with the right 9-bit value
 *      (values chosen so a reversed or shifted bit order gives a different register or value),
 *    - error is 0 when write_ready comes back, and the model saw no protocol error.
 *  Then a write to the wrong address (0x1B): the model must refuse it and error must be 1 when write_ready comes
 *  back; and a good write after it must succeed with error 0 again.
 */
module tb_i2c_master;
    import wm8731_pkg::*;

    localparam realtime T = 50_000;               // 20 kHz bit clock, as set_audio_encoder uses in simulation

    logic clk = 1'b0;
    always #(T/2) clk = ~clk;
    logic scl_phase = 1'b0;                        // SCL phase: high from each falling edge of clk until 100 ns before the rising one
    initial begin #(T); forever begin scl_phase = 1'b1; #(T/2 - 100); scl_phase = 1'b0; #(T/2 + 100); end end

    logic scl;
    wire  sda;
    pullup (sda);                                  // the pull-up resistor on the open-drain bus

    logic [6:0] slav_addr  = 7'h1A;
    logic [7:0] reg_addr   = '0;
    logic [7:0] write_data = '0;
    logic       write_valid = 1'b0;
    logic       write_ready;
    logic       error;

    i2c_master dut (
        .clk(clk), .scl_phase(scl_phase), .i2c_scl(scl), .i2c_sda(sda),
        .slav_addr(slav_addr), .read_not_write(1'b0), .reg_addr(reg_addr),
        .write_data(write_data), .write_valid(write_valid), .write_ready(write_ready),
        .read_data(), .read_valid(), .read_ready(1'b0),
        .error(error));

    logic [8:0] regs [0:9];
    int write_count, error_count, nack_count;
    wm8731_control_if #(.VERBOSE(0)) slave (
        .scl(scl), .sda(sda), .regs(regs),
        .write_count(write_count), .error_count(error_count), .nack_count(nack_count));

    // One write; returns the value of `error` on the clock where write_ready comes back.
    task automatic send(input logic [6:0] addr, input logic [6:0] r, input logic [8:0] v, output logic err);
        int busy = 0;
        @(negedge clk);
        if (!write_ready) $fatal(1, "write_ready is 0 before a transfer");
        slav_addr = addr; reg_addr = {r, v[8]}; write_data = v[7:0]; write_valid = 1'b1;
        @(negedge clk);                            // the handshake happened on the rising edge in between
        write_valid = 1'b0;
        while (!write_ready) begin
            busy++;
            if (busy > 40) $fatal(1, "write_ready did not come back within 40 clocks");
            @(negedge clk);
        end
        if (busy < 25) $fatal(1, "write_ready came back after %0d clocks; a 3-byte transfer needs about 30", busy);
        err = error;
    endtask

    // register, value pairs: every register once, values with asymmetric bit patterns
    localparam logic [6:0] R [0:5] = '{7'd7, 7'd0, 7'd8, 7'd4, 7'd2, 7'd9};
    localparam logic [8:0] V [0:5] = '{9'h041, 9'h1A5, 9'h002, 9'h03D, 9'h10C, 9'h001};

    initial begin
        logic err;
        repeat (3) @(negedge clk);
        for (int i = 0; i < 6; i++) begin
            int n_before;
            n_before = write_count;
            send(7'h1A, R[i], V[i], err);
            repeat (2) @(negedge clk);             // the model stores the write at STOP
            if (err)                        $fatal(1, "write %0d: error = 1 for the right address", i);
            if (write_count != n_before + 1)  $fatal(1, "write %0d: the slave accepted %0d writes, expected 1", i, write_count - n_before);
            if (regs[R[i]] !== V[i])        $fatal(1, "write %0d: R%0d = 0x%03h, expected 0x%03h", i, R[i], regs[R[i]], V[i]);
        end

        begin
            int nacks, n_before;
            nacks = nack_count; n_before = write_count;
            send(7'h1B, 7'd5, 9'h0FF, err);        // nobody at 0x1B
            repeat (2) @(negedge clk);
            if (!err)                       $fatal(1, "wrong address: error = 0, expected 1 (no ACK)");
            if (nack_count == nacks)        $fatal(1, "wrong address: the slave did not refuse it");
            if (write_count != n_before)      $fatal(1, "wrong address: the slave stored a write");
        end

        send(7'h1A, 7'd5, 9'h006, err);            // recovers
        repeat (2) @(negedge clk);
        if (err || regs[5] !== 9'h006)      $fatal(1, "write after a refused one: error = %b, R5 = 0x%03h", err, regs[5]);

        if (error_count != 0) $fatal(1, "the slave saw %0d I2C protocol error(s)", error_count);
        $display("ALL TESTS PASSED: i2c_master");
        $finish;
    end

    initial begin
        #(T * 40 * 12);
        $fatal(1, "timeout");
    end
endmodule
