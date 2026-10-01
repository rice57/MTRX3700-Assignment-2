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
    logic /* FILL-IN VARIABLES */
    /* Complete remaining block here */

    // State typedef enum here! (See 3.1 code snippets)
    typedef enum logic [1:0] {/* FILL-IN */} state_type;
    state_type /* FILL-IN */;
    
    // always_comb for next_state_logic here! (See 3.1 code snippets)
    // Set the default next state as the current state
    
    /* Complete code block here */
    
    // always_ff for FSM state variable flip-flops here! (See 3.1 code snippets)
    // Set the current state as the next state (Think about whether a blocking or non-blocking assignment should be used here)

    /* Complete code block here */

    // Continuously assign outputs of reset, up, enable and led_on based on the current state here! (See 3.1 code snippets)

    /* Complete code block here */

endmodule
