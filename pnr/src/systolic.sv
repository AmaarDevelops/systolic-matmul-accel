`timescale 1ns/1ps

// ============================================================================
// 4x4 weight-stationary systolic array for int8 matmul -> int32
// Y = X @ W, where X is 4x4 int8, W is 4x4 int8, Y is 4x4 int32
// ============================================================================

module systolic #(
    parameter DATA_W = 8,
    parameter ACC_W  = 32
) (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic                       load_w,
    input  logic signed [DATA_W-1:0]   w00, w01, w02, w03,
    input  logic signed [DATA_W-1:0]   w10, w11, w12, w13,
    input  logic signed [DATA_W-1:0]   w20, w21, w22, w23,
    input  logic signed [DATA_W-1:0]   w30, w31, w32, w33,
    input  logic                       valid_in,
    input  logic signed [DATA_W-1:0]   x0_in, x1_in, x2_in, x3_in,
    output logic                       valid_out,
    output logic signed [ACC_W-1:0]    y0_out, y1_out, y2_out, y3_out
);

    // Diagonal valid wave
    logic v0, v1, v2, v3, v4, v5, v6;
    assign v0 = valid_in;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0;
            v4 <= 1'b0; v5 <= 1'b0; v6 <= 1'b0;
        end else begin
            v1 <= v0;
            v2 <= v1;
            v3 <= v2;
            v4 <= v3;
            v5 <= v4;
            v6 <= v5;
        end
    end

    // Weight array
    logic signed [DATA_W-1:0] w_arr [0:3][0:3];
    always_comb begin
        w_arr[0][0] = w00; w_arr[0][1] = w01; w_arr[0][2] = w02; w_arr[0][3] = w03;
        w_arr[1][0] = w10; w_arr[1][1] = w11; w_arr[1][2] = w12; w_arr[1][3] = w13;
        w_arr[2][0] = w20; w_arr[2][1] = w21; w_arr[2][2] = w22; w_arr[2][3] = w23;
        w_arr[3][0] = w30; w_arr[3][1] = w31; w_arr[3][2] = w32; w_arr[3][3] = w33;
    end

    logic signed [DATA_W-1:0] x_out_mat [0:3][0:3];
    logic signed [ACC_W-1:0]  ps_out_mat [0:3][0:3];
    logic                     v_out_mat [0:3][0:3];

    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : g_row
            for (j = 0; j < 4; j = j + 1) begin : g_col

                logic signed [DATA_W-1:0] x_in_pe;
                if (j == 0) begin : g_x_ext
                    case (i)
                        0: assign x_in_pe = x0_in;
                        1: assign x_in_pe = x1_in;
                        2: assign x_in_pe = x2_in;
                        3: assign x_in_pe = x3_in;
                    endcase
                end else begin : g_x_left
                    assign x_in_pe = x_out_mat[i][j-1];
                end

                logic signed [ACC_W-1:0] ps_in_pe;
                if (i == 0) begin : g_ps_zero
                    assign ps_in_pe = '0;
                end else begin : g_ps_above
                    assign ps_in_pe = ps_out_mat[i-1][j];
                end

                logic valid_for_pe;
                always_comb begin
                    case (i + j)
                        0: valid_for_pe = v0;
                        1: valid_for_pe = v1;
                        2: valid_for_pe = v2;
                        3: valid_for_pe = v3;
                        4: valid_for_pe = v4;
                        5: valid_for_pe = v5;
                        6: valid_for_pe = v6;
                        default: valid_for_pe = 1'b0;
                    endcase
                end

                pe #(.DATA_W(DATA_W), .ACC_W(ACC_W)) u_pe (
                    .clk       (clk),
                    .rst_n     (rst_n),
                    .load_w    (load_w),
                    .valid_in  (valid_for_pe),
                    .x_in      (x_in_pe),
                    .w_in      (w_arr[i][j]),
                    .ps_in     (ps_in_pe),
                    .valid_out (v_out_mat[i][j]),
                    .x_out     (x_out_mat[i][j]),
                    .ps_out    (ps_out_mat[i][j]),
                    .y_out     ()
                );
            end
        end
    endgenerate

    assign y0_out = ps_out_mat[3][0];
    assign y1_out = ps_out_mat[3][1];
    assign y2_out = ps_out_mat[3][2];
    assign y3_out = ps_out_mat[3][3];
    assign valid_out = v_out_mat[3][3];

endmodule
