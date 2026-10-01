/* 
note_scheduler.sv
This module is responsible for scheduling the spawning of notes in a rhythm game. 
It takes in the status of the lanes (whether they are busy or ready to accept a new note) 
and a random value that represents the note to be spawned. 
The module outputs a one-hot signal to enable one of the lanes to accept the new note 
and provides the corresponding note value on a shared bus.
*/

module note_scheduler #(
  parameter int NUM_LANES = 4
) (
  input  logic                 clk,
  input  logic                 rst,          

  input  logic [NUM_LANES-1:0] lane_busy,     // status of the 4 lanes, 0 = ready to accept a value
  input  logic [3:0]           random_value,  // from the lfsr, represents the beginning countdown value to be spawned

  output logic [NUM_LANES-1:0] spawn_enable,     // one-hot, enable one lane to accept the random_value
  output logic [3:0]           spawn_value  // shared bus: lane that is granted spawn_enable gets this value
);


  logic [NUM_LANES-1:0] onehot;
  logic                 selected;

  always_comb begin
    onehot   = '0;
    selected = 1'b0;

    // Iterate through the lanes and select the first available lane that is not busy and not already selected.
    for (int i = 0; i < NUM_LANES; i++) begin
      if (!lane_busy[i] && !spawn_enable[i] && !selected) begin
        onehot[i] = 1'b1;
        selected  = 1'b1;
      end
    end
  end

  // The spawn_enable signal is set to the one-hot value of the first available lane,
  // and the spawn_value is set to the random_value provided.
  always_ff @(posedge clk) begin
    if (rst) begin
      spawn_enable <= '0;
      spawn_value  <= '0;
    end else if ((lane_busy != '1)) begin
      spawn_enable <= onehot;
      spawn_value  <= random_value;
    end else begin
      spawn_enable <= '0;
      spawn_value  <= '0;
    end
  end

endmodule