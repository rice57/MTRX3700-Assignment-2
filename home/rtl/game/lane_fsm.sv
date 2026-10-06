/* 
* lane state machine - one hot encoded 
* 4 states - S_IDLE, S_COUNT, S_ZERO, S_RESOLVE 
*/

module lane_fsm (
    input  logic clk,                    
    input  logic rst,                    // level - active high 
    input  logic tick,                   // shared pulse - should be input by top level
    input  logic press,                  // button input - should be edge detected
    input  logic spawn_en,               // input from not to start a note now - active high
    input  logic [3:0]  spawn_val,       // binary min-1 max-9
    input  logic [25:0] perfect_cycles,  // perfect window in cycles
    output logic busy,                   // output that lane is busy
    output logic [3:0] digit,            // current number on lane
    output logic blank,                  // blank ouput in idle state
    output logic hit,                    // 1 cycle pulses for scoring - perfect, hit, miss
    output logic perfect,                
    output logic miss                   
);

    typedef enum logic [3:0] {
        S_IDLE    = 4'b0001,
        S_COUNT   = 4'b0010,
        S_ZERO    = 4'b0100,
        S_RESOLVE = 4'b1000
    } lane_state_t;

    lane_state_t state;

    logic [3:0]  count;      // countdown value
    logic [31:0] win_cnt;    // clock cycles elapsed since entering S_ZERO

    assign busy  = (state != S_IDLE);
    assign blank = (state == S_IDLE) || (state == S_RESOLVE);
    assign digit = count;

    always_ff @(posedge clk) begin
        hit     <= 1'b0;
        perfect <= 1'b0;
        miss    <= 1'b0;

        if (rst) begin
            state   <= S_IDLE;
            count   <= 4'd0;
            win_cnt <= 26'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (spawn_en) begin
                        state <= S_COUNT;
                        count <= spawn_val;
                    end else if (press) begin
                        // Press on a blank lane: breaks the multiplier streak only - no note is lost
                        miss <= 1'b1;
                    end
                end

                S_COUNT: begin
                    if (press) begin
                        state <= S_RESOLVE;      // early press - note lost
                        miss  <= 1'b1;
                    end else if (tick) begin
                        if (count <= 4'd1) begin
                            state   <= S_ZERO;
                            count   <= 4'd0;
                            win_cnt <= 26'd0; 
                        end else begin
                            count <= count - 4'd1;
                        end
                    end
                end

                S_ZERO: begin
                    if (press) begin
                        state <= S_RESOLVE;
                        if (win_cnt < perfect_cycles)
                            perfect <= 1'b1;      // pressed inside the perfect window
                        else
                            hit <= 1'b1;
                    end else if (tick) begin
                        state <= S_RESOLVE;       // next tick closes the window
                        miss  <= 1'b1;
                    end else begin
                        win_cnt <= win_cnt + 26'd1;  
                    end
                end

                S_RESOLVE: begin
                    state <= S_IDLE;            // goes back to S_IDLE next cycle
                end                             // hold blank high for one cycle right after scoring
                                                // give downstream logic one cycle
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
