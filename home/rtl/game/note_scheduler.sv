/*
note_scheduler.sv
This module is responsible for scheduling the spawning of notes in a rhythm game.
It takes in the status of the lanes (whether they are busy or ready to accept a new note)
and a random value that represents the note to be spawned.
The module outputs a one-hot signal to enable one of the lanes to accept the new note
and provides the corresponding note value on a shared bus.

CHANGED FOR ASSIGNMENT 2 (documented change to a reused module)
  A2 requires that AT MOST ONE LANE IS IN ITS HIT WINDOW AT A TIME. The A1 version spawned into
  every free lane on every clock, so two lanes could reach 0 on the same beat. Two changes:

  1. A note may only spawn on the clock right after a beat tick (`tick` is now an input and is
     delayed by one clock here). Lanes count down on tick, so at that moment every lane's count is
     settled for a whole beat and the comparison in (2) cannot race a decrement. At most one note
     spawns per beat.

  2. The new note's countdown value must differ from the count of every lane that is still
     counting down (lane_digit / lane_blank are now inputs). All lanes lose 1 per tick, so two
     notes reach 0 on the same tick only if their counts are equal now; refusing equal counts
     means no two lanes are ever in S_ZERO together. A lane already in S_ZERO leaves it on the
     next tick, the same tick a new count of 1 would arrive, so it never overlaps either.
     If the random value clashes, nothing spawns this beat; the next beat has a new random value.

  Everything else (first free lane wins, the value comes from rng, the registered one-hot output)
  is unchanged.
*/

module note_scheduler #(
  parameter int NUM_LANES = 4
) (
  input  logic                   clk,
  input  logic                   rst,

  input  logic                   tick,          // A2: the shared beat tick (lanes count down on it)
  input  logic [NUM_LANES-1:0]   lane_busy,     // status of the 4 lanes, 0 = ready to accept a value
  input  logic [NUM_LANES-1:0]   lane_blank,    // A2: lane_fsm's blank (1 in S_IDLE / S_RESOLVE)
  input  logic [4*NUM_LANES-1:0] lane_digit,    // A2: lane_fsm's digit (its count), lane i at [4i +: 4]
  input  logic [3:0]             random_value,  // from the lfsr, represents the beginning countdown value to be spawned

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

  // A2 (1): spawn only on the clock after a tick
  logic tick_d;
  always_ff @(posedge clk) begin
    if (rst) tick_d <= 1'b0;
    else     tick_d <= tick;
  end

  // A2 (2): would this value reach 0 on the same tick as a lane already counting down?
  // A lane is counting down when it shows a digit (not blank) that is not 0 (S_COUNT).
  logic clash;
  always_comb begin
    clash = 1'b0;
    for (int i = 0; i < NUM_LANES; i++) begin
      if (!lane_blank[i] && lane_digit[4*i +: 4] != 4'd0 && lane_digit[4*i +: 4] == random_value)
        clash = 1'b1;
    end
  end

  // The spawn_enable signal is set to the one-hot value of the first available lane,
  // and the spawn_value is set to the random_value provided.
  always_ff @(posedge clk) begin
    if (rst) begin
      spawn_enable <= '0;
      spawn_value  <= '0;
    end else if ((lane_busy != '1) && tick_d && !clash) begin     // A2: + tick_d, + !clash
      spawn_enable <= onehot;
      spawn_value  <= random_value;
    end else begin
      spawn_enable <= '0;
      spawn_value  <= '0;
    end
  end

endmodule
