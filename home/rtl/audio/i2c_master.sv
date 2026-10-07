module i2c_master (
    input  clk,      // I2C state clock: 20 kHz on the board and in the testbenches. SCL runs at clk / 2 (10 kHz).

    output i2c_scl,  // I2C clock
    inout  i2c_sda,  // I2C DATA

    input  [6:0] slav_addr,
    input  read_not_write,
    input  [7:0] reg_addr,

    input  [7:0] write_data,
    input  write_valid,
    output logic write_ready,

    output logic [7:0] read_data,
    output logic read_valid,
    input  read_ready,

    output logic error
);
    /*
     * Each bit takes two clk cycles, and SCL and SDA both come straight from flip-flops:
     *
     *   ph         0     1     0     1
     *   SCL      --|_____|-----|_____|---   falls at the start of a bit, rises halfway   (posedge flip-flop)
     *   SDA      ===X===========X=========   changes in the middle of SCL low            (negedge flip-flop)
     *   ACK read          ^           ^      in the middle of SCL high                   (negedge)
     *
     * The lesson version drove SCL = scl_idle | ~clk and changed SDA on the same clock edge that made SCL fall,
     * so SDA could reach the pin first. On the board that gave false START/STOP conditions and the codec lost
     * register writes (2 of 11, every time). Here SDA never moves within a quarter bit (25 us) of an SCL edge.
     * START: SDA falls in the middle of the START bit (SCL high). STOP: SDA rises in the middle of STOP2.
     * A transfer takes 31 bits = 62 clocks.
     */
    enum logic [3:0] {INIT, START, SLAVE_ADDR, READ_OR_WRITE, ACK1, REG_ADDR, ACK2, DATA, ACK3, STOP0, STOP1, STOP2} state = INIT, next_state;
    logic       ph      = 1'b0;     // 0 = first half of the bit (SCL low), 1 = second half (SCL high)
    logic [2:0] counter = 3'd0;     // bit index within the address / register / data byte
    logic       scl_r   = 1'b1;     // SCL flip-flop
    logic       sda_r   = 1'b1;     // SDA flip-flop: 1 = released (high impedance), 0 = pulled low
    logic       sda_set;            // the SDA level the current state wants
    logic       next_idle;          // SCL stays high for the whole of next_state

    logic  [6:0] slav_addr_temp;
    logic  [7:0] write_data_temp;
    logic  [7:0] reg_addr_temp;
    logic        read_not_write_temp;

    assign i2c_scl = scl_r;
    assign i2c_sda = sda_r ? 1'bz : 1'b0;

    logic ack_1 = 1'b0, ack_2 = 1'b0, ack_3 = 1'b0;   // 1 = no acknowledge (NACK) on that byte
    assign error = ack_1 | ack_2 | ack_3;

    assign read_data  = '0;          // reads are not implemented
    assign read_valid = 1'b0;

    always_comb begin : fsm_next_state
        next_state = INIT;
        case (state)
            INIT:          next_state = (write_valid && write_ready) ? START : INIT;
            START:         next_state = SLAVE_ADDR;
            SLAVE_ADDR:    next_state = (counter == 3'd6) ? READ_OR_WRITE : SLAVE_ADDR;
            READ_OR_WRITE: next_state = ACK1;
            ACK1:          next_state = REG_ADDR;
            REG_ADDR:      next_state = (counter == 3'd7) ? ACK2 : REG_ADDR;
            ACK2:          next_state = DATA;
            DATA:          next_state = (counter == 3'd7) ? ACK3 : DATA;
            ACK3:          next_state = STOP0;
            STOP0:         next_state = STOP1;
            STOP1:         next_state = STOP2;
            STOP2:         next_state = INIT;
        endcase
    end

    always_comb begin
        case (next_state)
            INIT, START, STOP1, STOP2: next_idle = 1'b1;
            default:                   next_idle = 1'b0;
        endcase
    end

    always_comb begin : fsm_output
        write_ready = (state == INIT);
        case (state)
            START:         sda_set = 1'b0;
            SLAVE_ADDR:    sda_set = slav_addr_temp[3'd6 - counter];
            READ_OR_WRITE: sda_set = read_not_write_temp;
            REG_ADDR:      sda_set = reg_addr_temp[3'd7 - counter];
            DATA:          sda_set = write_data_temp[3'd7 - counter];
            STOP0, STOP1:  sda_set = 1'b0;
            default:       sda_set = 1'b1;            // INIT, ACK1-3, STOP2: released
        endcase
    end

    always_ff @(posedge clk) begin : registers
        if (state == INIT) begin
            ph    <= 1'b0;
            scl_r <= 1'b1;
            if (write_valid && write_ready) begin       // handshake: take the transfer, START next
                state               <= START;
                slav_addr_temp      <= slav_addr;
                write_data_temp     <= write_data;
                reg_addr_temp       <= reg_addr;
                read_not_write_temp <= read_not_write;
            end
        end else if (!ph) begin                         // halfway through the bit: SCL rises
            ph    <= 1'b1;
            scl_r <= 1'b1;
        end else begin                                  // end of the bit: next state, SCL falls unless idle
            ph      <= 1'b0;
            state   <= next_state;
            scl_r   <= next_idle;
            counter <= (state == SLAVE_ADDR || state == REG_ADDR || state == DATA) ? counter + 3'd1 : 3'd0;
        end
    end

    always_ff @(negedge clk) begin : sda_and_ack
        if (!ph) sda_r <= sda_set;                      // middle of SCL low (or of a bit where SCL stays high)
        else begin                                      // middle of SCL high: read the ACK bit
            case (state)
                ACK1:    ack_1 <= i2c_sda;
                ACK2:    ack_2 <= i2c_sda;
                ACK3:    ack_3 <= i2c_sda;
                default: ;
            endcase
        end
        if (state == START) begin ack_1 <= 1'b0; ack_2 <= 1'b0; ack_3 <= 1'b0; end   // kept through INIT for `error`
    end

    always_comb if (read_not_write) $error("I2C read transaction not implemented!");

endmodule
