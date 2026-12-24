`timescale 1ns/1ps

module tb_systolic;
    logic clk, rst_n, load_w, valid_in;
    logic signed [7:0] w00, w01, w02, w03;
    logic signed [7:0] w10, w11, w12, w13;
    logic signed [7:0] w20, w21, w22, w23;
    logic signed [7:0] w30, w31, w32, w33;
    logic signed [7:0] x0_in, x1_in, x2_in, x3_in;
    logic valid_out;
    logic signed [31:0] y0_out, y1_out, y2_out, y3_out;

    systolic #(.DATA_W(8), .ACC_W(32)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .load_w(load_w),
        .w00(w00), .w01(w01), .w02(w02), .w03(w03),
        .w10(w10), .w11(w11), .w12(w12), .w13(w13),
        .w20(w20), .w21(w21), .w22(w22), .w23(w23),
        .w30(w30), .w31(w31), .w32(w32), .w33(w33),
        .valid_in(valid_in),
        .x0_in(x0_in), .x1_in(x1_in), .x2_in(x2_in), .x3_in(x3_in),
        .valid_out(valid_out),
        .y0_out(y0_out), .y1_out(y1_out), .y2_out(y2_out), .y3_out(y3_out)
    );

    always #5 clk = ~clk;

    task automatic check(input logic signed [31:0] got,
                         input logic signed [31:0] exp,
                         input string name);
        if (got !== exp)
            $display("FAIL %s: got %0d, expected %0d", name, got, exp);
        else
            $display("PASS %s = %0d", name, got);
    endtask

    // Drive one row of X: valid_in pulse at start, x_in[i] staggered
    task automatic run_row(
        input logic signed [7:0] xm0, xm1, xm2, xm3,
        input logic signed [31:0] ey0, ey1, ey2, ey3,
        input int row_m
    );
        // Cycle 0: valid_in = 1, x0_in = xm0 (enters PE[0][0])
        @(negedge clk);
        valid_in = 1; x0_in = xm0; x1_in = 0; x2_in = 0; x3_in = 0;
        // Cycle 1: valid_in = 0, x1_in = xm1 (enters PE[1][0])
        @(negedge clk);
        valid_in = 0; x0_in = 0; x1_in = xm1;
        // Cycle 2: x2_in = xm2 (enters PE[2][0])
        @(negedge clk);
        x1_in = 0; x2_in = xm2;
        // Cycle 3: x3_in = xm3 (enters PE[3][0])
        @(negedge clk);
        x2_in = 0; x3_in = xm3;
        // Cycle 4: clear x3_in
        @(negedge clk);
        x3_in = 0;

        // Wait 4 more cycles for ps to drain to bottom row
        repeat (4) @(negedge clk);

        #1;
        check(y0_out, ey0, $sformatf("Y[%0d][0]", row_m));
        check(y1_out, ey1, $sformatf("Y[%0d][1]", row_m));
        check(y2_out, ey2, $sformatf("Y[%0d][2]", row_m));
        check(y3_out, ey3, $sformatf("Y[%0d][3]", row_m));

        // Pause 1 cycle before next row
        @(negedge clk);
    endtask

    initial begin
        clk = 0; rst_n = 0;
        load_w = 0; valid_in = 0;
        w00 = 0; w01 = 0; w02 = 0; w03 = 0;
        w10 = 0; w11 = 0; w12 = 0; w13 = 0;
        w20 = 0; w21 = 0; w22 = 0; w23 = 0;
        w30 = 0; w31 = 0; w32 = 0; w33 = 0;
        x0_in = 0; x1_in = 0; x2_in = 0; x3_in = 0;

        #20 rst_n = 1;

        // Test: 2x2 matmul in top-left corner
        // X = [[1,2],[3,4]]   W = [[5,6],[7,8]]
        // Expected Y = [[19,22],[43,50]]
        w00 = 5; w01 = 6; w02 = 0; w03 = 0;
        w10 = 7; w11 = 8; w12 = 0; w13 = 0;
        w20 = 0; w21 = 0; w22 = 0; w23 = 0;
        w30 = 0; w31 = 0; w32 = 0; w33 = 0;
        @(negedge clk); load_w = 1;
        @(posedge clk); #1; load_w = 0;

        run_row(1, 2, 0, 0, 19, 22,  0,  0, 0);
        run_row(3, 4, 0, 0, 43, 50,  0,  0, 1);
        run_row(0, 0, 0, 0,  0,  0,  0,  0, 2);
        run_row(0, 0, 0, 0,  0,  0,  0,  0, 3);

        $display("Systolic array tests complete.");
        $finish;
    end
endmodule
