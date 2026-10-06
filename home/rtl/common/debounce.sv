module debounce #(
  parameter int DELAY_COUNTS = 2500 // 50us with clk period 20ns; override in sim/tb
) (
    input  logic clk, rst, button,
    output logic button_pressed,
    output logic button_edge_press
);
  // synchronizer to synchronize `button`.
  logic button_sync;
  logic prev_button;
  logic [11:0] count;
  logic button_pressed_delayed;
 
  synchroniser button_synchroniser (.clk(clk), .x(button), .y(button_sync)); // get rid of metastable
 
  // Set the count flip-flop (counts up until reached the desired delay):
  always_ff @(posedge clk) begin : counter
      if (rst) begin
        count <= 0;
      end
      else if (button_sync != prev_button) begin // check for change in level
        count <= 0;
      end
      else if (count == DELAY_COUNTS) begin // stop counting as hit delay
        count <= count;
      end
      else begin
        count <= count + 1;
      end
  end
 
  // Set the prev_button flip-flop when level changes:
  always_ff @(posedge clk) begin
    if (rst) begin
      prev_button <= 1'b0;
    end
    else if (button_sync != prev_button) begin
      prev_button <= button_sync; // change in level set previous to the current button sync
    end
    else begin
      prev_button <= prev_button; // no level change -> keeps prev as is
    end
  end
 
  // Set the button_pressed flip-flop:
  always_ff @(posedge clk) begin
    if (rst) begin
      button_pressed <= 1'b0;
    end
    else if (button_sync == prev_button && count == DELAY_COUNTS) begin
      button_pressed <= prev_button;           // if level hasn't changed and count has reached
    end                                        // trust button has been pressed
    else begin
      button_pressed <= button_pressed;        // keeps level until a level change happens
    end                                        // i.e. holding the key holds this level high
  end
 
  // edge detect the debounced level above
  always_ff @(posedge clk) begin
    if (rst) begin
      button_pressed_delayed <= 1'b0;
    end
    else begin
      button_pressed_delayed <= button_pressed;  // holds button_pressed value from prev clk edge
    end
  end
 
  // Rising-edge pulse only: exactly one cycle per physical press, no matter how long
  // the key is held down afterwards. This is the signal downstream logic must use --
  // it is the entire defence of R11 ("holding must not win").
  assign button_edge_press = button_pressed & ~button_pressed_delayed;
 
endmodule
 