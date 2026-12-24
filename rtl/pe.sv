`timescale 1ns/1ps

// ============================================================================
// Processing Element (PE) - one MAC unit of the systolic array
//
// - Holds a stationary int8 weight (loaded via load_w + w_in)
// - Receives X (int8) from left and ps (partial sum, int32) from above
// - Computes: ps_sum = ps_in + x_in * weight
// - Registers X and ps (1-cycle latency for systolic propagation)
// - valid_in/valid_out pass the "data valid this cycle" signal
// ============================================================================

module pe #(
    parameter DATA_W = 8,
    parameter ACC_W  = 32
) (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic                       load_w,
    input  logic                       valid_in,
    input  logic signed [DATA_W-1:0]   x_in,
    input  logic signed [DATA_W-1:0]   w_in,
    input  logic signed [ACC_W-1:0]    ps_in,
    output logic                       valid_out,
    output logic signed [DATA_W-1:0]   x_out,
    output logic signed [ACC_W-1:0]    ps_out,
    output logic signed [ACC_W-1:0]    y_out
);

    logic signed [DATA_W-1:0] weight;
    logic signed [ACC_W-1:0]  ps;
    logic signed [DATA_W-1:0] x_reg;
    logic                     valid_reg;

    logic signed [2*DATA_W-1:0] product;
    logic signed [ACC_W-1:0]    product_ext;
    logic signed [ACC_W-1:0]    ps_sum;

    assign product     = x_in * weight;
    assign product_ext = {{(ACC_W - 2*DATA_W){product[2*DATA_W-1]}}, product};
    assign ps_sum      = ps_in + product_ext;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            weight    <= '0;
            ps        <= '0;
            x_reg     <= '0;
            valid_reg <= 1'b0;
        end else begin
            if (load_w) weight <= w_in;
            valid_reg <= valid_in;
            if (valid_in) begin
                ps    <= ps_sum;
                x_reg <= x_in;
            end
        end
    end

    assign valid_out = valid_reg;
    assign x_out     = x_reg;
    assign ps_out    = ps;
    assign y_out     = ps;

endmodule
