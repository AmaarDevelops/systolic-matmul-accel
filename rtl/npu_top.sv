`timescale 1ns/1ps

// ============================================================================
// npu_top - 4x4 int8 systolic matmul accelerator with FSM controller
//
//   start pulse -> LOAD_W -> (4 rows: ROW_FEED x4 + ROW_DRAIN x4) -> DONE
//
// Interface: 16 weights (int8), 16 X (int8), 16 Y (int32).
// Total latency: ~34 cycles for a full 4x4 matmul.
// ============================================================================

module npu_top #(
    parameter DATA_W = 8,
    parameter ACC_W  = 32
) (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic                       start,
    output logic                       done,
    // Weights: 4x4 int8
    input  logic signed [DATA_W-1:0]   w00, w01, w02, w03,
    input  logic signed [DATA_W-1:0]   w10, w11, w12, w13,
    input  logic signed [DATA_W-1:0]   w20, w21, w22, w23,
    input  logic signed [DATA_W-1:0]   w30, w31, w32, w33,
    // X: 4x4 int8
    input  logic signed [DATA_W-1:0]   x00, x01, x02, x03,
    input  logic signed [DATA_W-1:0]   x10, x11, x12, x13,
    input  logic signed [DATA_W-1:0]   x20, x21, x22, x23,
    input  logic signed [DATA_W-1:0]   x30, x31, x32, x33,
    // Y: 4x4 int32
    output logic signed [ACC_W-1:0]    y00, y01, y02, y03,
    output logic signed [ACC_W-1:0]    y10, y11, y12, y13,
    output logic signed [ACC_W-1:0]    y20, y21, y22, y23,
    output logic signed [ACC_W-1:0]    y30, y31, y32, y33
);

    // ------------------------------------------------------------------------
    // FSM
    // ------------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_IDLE      = 3'd0,
        S_LOAD_W    = 3'd1,
        S_ROW_FEED  = 3'd2,
        S_ROW_DRAIN = 3'd3,
        S_DONE      = 3'd4
    } state_t;
    state_t state, next_state;

    logic [1:0] row_idx;    // 0..3: which row of X/Y we're processing
    logic [1:0] feed_ctr;   // 0..3: stagger position within feed
    logic [1:0] drain_ctr;  // 0..3: which Y column to capture

    // Internal storage
    logic signed [DATA_W-1:0] x_reg [0:3][0:3];
    logic signed [ACC_W-1:0]  y_reg [0:3][0:3];

    // Systolic array interface
    logic load_w_sig;
    logic valid_in_sig;
    logic signed [DATA_W-1:0] xa, xb, xc, xd;
    logic valid_out_sig;
    logic signed [ACC_W-1:0] ya, yb, yc, yd;

    systolic #(.DATA_W(DATA_W), .ACC_W(ACC_W)) u_arr (
        .clk      (clk),
        .rst_n    (rst_n),
        .load_w   (load_w_sig),
        .w00(w00), .w01(w01), .w02(w02), .w03(w03),
        .w10(w10), .w11(w11), .w12(w12), .w13(w13),
        .w20(w20), .w21(w21), .w22(w22), .w23(w23),
        .w30(w30), .w31(w31), .w32(w32), .w33(w33),
        .valid_in  (valid_in_sig),
        .x0_in     (xa), .x1_in(xb), .x2_in(xc), .x3_in(xd),
        .valid_out (valid_out_sig),
        .y0_out    (ya), .y1_out(yb), .y2_out(yc), .y3_out(yd)
    );

    // ------------------------------------------------------------------------
    // Combinational drive to the systolic array
    // ------------------------------------------------------------------------
    always_comb begin
        load_w_sig   = 1'b0;
        valid_in_sig = 1'b0;
        xa = '0; xb = '0; xc = '0; xd = '0;

        case (state)
            S_LOAD_W: begin
                load_w_sig = 1'b1;
            end
            S_ROW_FEED: begin
                case (feed_ctr)
                    2'd0: begin
                        valid_in_sig = 1'b1;
                        xa = x_reg[row_idx][0];
                    end
                    2'd1: xb = x_reg[row_idx][1];
                    2'd2: xc = x_reg[row_idx][2];
                    2'd3: xd = x_reg[row_idx][3];
                endcase
            end
            default: ;
        endcase
    end

    // ------------------------------------------------------------------------
    // State register
    // ------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_IDLE;
        else        state <= next_state;
    end

    // ------------------------------------------------------------------------
    // Next-state logic
    // ------------------------------------------------------------------------
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE:      if (start) next_state = S_LOAD_W;
            S_LOAD_W:    next_state = S_ROW_FEED;
            S_ROW_FEED:  if (feed_ctr == 2'd3) next_state = S_ROW_DRAIN;
            S_ROW_DRAIN: if (drain_ctr == 2'd3) begin
                             if (row_idx == 2'd3) next_state = S_DONE;
                             else                 next_state = S_ROW_FEED;
                         end
            S_DONE:      next_state = S_IDLE;
            default:     next_state = S_IDLE;
        endcase
    end

    // ------------------------------------------------------------------------
    // Counters + X/Y storage
    // ------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row_idx   <= '0;
            feed_ctr  <= '0;
            drain_ctr <= '0;
            // Reset X and Y registers to 0
            x_reg[0][0] <= '0; x_reg[0][1] <= '0; x_reg[0][2] <= '0; x_reg[0][3] <= '0;
            x_reg[1][0] <= '0; x_reg[1][1] <= '0; x_reg[1][2] <= '0; x_reg[1][3] <= '0;
            x_reg[2][0] <= '0; x_reg[2][1] <= '0; x_reg[2][2] <= '0; x_reg[2][3] <= '0;
            x_reg[3][0] <= '0; x_reg[3][1] <= '0; x_reg[3][2] <= '0; x_reg[3][3] <= '0;
            y_reg[0][0] <= '0; y_reg[0][1] <= '0; y_reg[0][2] <= '0; y_reg[0][3] <= '0;
            y_reg[1][0] <= '0; y_reg[1][1] <= '0; y_reg[1][2] <= '0; y_reg[1][3] <= '0;
            y_reg[2][0] <= '0; y_reg[2][1] <= '0; y_reg[2][2] <= '0; y_reg[2][3] <= '0;
            y_reg[3][0] <= '0; y_reg[3][1] <= '0; y_reg[3][2] <= '0; y_reg[3][3] <= '0;
        end else begin
            case (state)
                S_IDLE: begin
                    row_idx   <= '0;
                    feed_ctr  <= '0;
                    drain_ctr <= '0;
                end
                S_LOAD_W: begin
                    // Latch X inputs (weights go straight through to PEs via load_w)
                    x_reg[0][0] <= x00; x_reg[0][1] <= x01; x_reg[0][2] <= x02; x_reg[0][3] <= x03;
                    x_reg[1][0] <= x10; x_reg[1][1] <= x11; x_reg[1][2] <= x12; x_reg[1][3] <= x13;
                    x_reg[2][0] <= x20; x_reg[2][1] <= x21; x_reg[2][2] <= x22; x_reg[2][3] <= x23;
                    x_reg[3][0] <= x30; x_reg[3][1] <= x31; x_reg[3][2] <= x32; x_reg[3][3] <= x33;
                end
                S_ROW_FEED: begin
                    if (feed_ctr == 2'd3) begin
                        feed_ctr  <= '0;
                        drain_ctr <= '0;
                    end else begin
                        feed_ctr <= feed_ctr + 1;
                    end
                end
                S_ROW_DRAIN: begin
                    // Capture Y column outputs at the right drain cycle
                    case (drain_ctr)
                        2'd0: y_reg[row_idx][0] <= ya;
                        2'd1: y_reg[row_idx][1] <= yb;
                        2'd2: y_reg[row_idx][2] <= yc;
                        2'd3: y_reg[row_idx][3] <= yd;
                    endcase

                    if (drain_ctr == 2'd3) begin
                        if (row_idx != 2'd3) begin
                            row_idx <= row_idx + 1;
                            drain_ctr <= '0;
                        end
                    end else begin
                        drain_ctr <= drain_ctr + 1;
                    end
                end
                S_DONE: ;
                default: ;
            endcase
        end
    end

    // ------------------------------------------------------------------------
    // Outputs
    // ------------------------------------------------------------------------
    assign done = (state == S_DONE);

    assign y00 = y_reg[0][0]; assign y01 = y_reg[0][1]; assign y02 = y_reg[0][2]; assign y03 = y_reg[0][3];
    assign y10 = y_reg[1][0]; assign y11 = y_reg[1][1]; assign y12 = y_reg[1][2]; assign y13 = y_reg[1][3];
    assign y20 = y_reg[2][0]; assign y21 = y_reg[2][1]; assign y22 = y_reg[2][2]; assign y23 = y_reg[2][3];
    assign y30 = y_reg[3][0]; assign y31 = y_reg[3][1]; assign y32 = y_reg[3][2]; assign y33 = y_reg[3][3];

endmodule
