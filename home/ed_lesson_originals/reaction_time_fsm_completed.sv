module reaction_time_fsm #(
    parameter MAX_MS=2047    
)(
    input                             clk,
    input                             button_pressed,
    input        [$clog2(MAX_MS)-1:0] timer_value,
    output logic                      reset,
    output logic                      up,
    output logic                      enable,
    output logic                      led_on
);

    // Positive edge detection block here!
    logic button_q0, button_edge;
    /* Complete remaining block here */

    always_ff @(posedge clk) begin
        button_q0 <= button_pressed;
    end

    assign button_edge = (button_pressed > button_q0);

    // State typedef enum here! (See 3.1 code snippets)
    typedef enum logic [1:0] {
        S_RESET = 2'b00,
        S_COUNT_DOWN = 2'b01,
        S_COUNT_UP = 2'b10,
        S_PAUSE = 2'b11
    } state_type;
    state_type state, next_state;
    
    // always_comb for next_state_logic here! (See 3.1 code snippets)
    // Set the default next state as the current state
    

    always_comb begin
        next_state = state;
        case (state)
            S_RESET: begin
                if (button_edge)
                    next_state = S_COUNT_DOWN;
            end
            S_COUNT_DOWN: begin
                if (timer_value == 0)
                    next_state = S_COUNT_UP;
            end
            S_COUNT_UP: begin
                if (button_edge)
                    next_state = S_PAUSE;
            end
            S_PAUSE: begin
                if (button_edge)
                    next_state = S_RESET;
            end
            default: next_state = S_RESET;
        endcase
    end
    // always_ff for FSM state variable flip-flops here! (See 3.1 code snippets)
    // Set the current state as the next state (Think about whether a blocking or non-blocking assignment should be used here)

    always_ff @(posedge clk) begin
        state <= next_state;
    end
    // Continuously assign outputs of reset, up, enable and led_on based on the current state here! (See 3.1 code snippets)

    always_comb begin
        reset = 1'b0;
        up = 1'b0;
        enable = 1'b0;
        led_on = 1'b0;

        case (state)
            S_RESET: begin
                reset = 1'b1;
                up = 1'b0;
                enable = 1'b0;
                led_on = 1'b0;
            end
            S_COUNT_DOWN: begin
                reset = (timer_value == 0);
                up = 1'b1;
                enable = 1'b1;
                led_on = 1'b0;
            end
            S_COUNT_UP: begin
                reset = 1'b0;
                up = 1'b0;
                enable = 1'b1;
                led_on = 1'b1;
            end
            S_PAUSE: begin
                reset = 1'b0;
                up = 1'b0;
                enable = 1'b0;
                led_on = 1'b0;
            end
            default: begin
                reset = 1'b1;
                up = 1'b0;
                enable = 1'b0;
                led_on = 1'b0;
            end
        endcase
    end

endmodule
