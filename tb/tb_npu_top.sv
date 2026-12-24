`timescale 1ns/1ps

module tb_npu_top;
    logic clk, rst_n, start, done;
    logic signed [7:0] w00, w01, w02, w03, w10, w11, w12, w13;
    logic signed [7:0] w20, w21, w22, w23, w30, w31, w32, w33;
    logic signed [7:0] x00, x01, x02, x03, x10, x11, x12, x13;
    logic signed [7:0] x20, x21, x22, x23, x30, x31, x32, x33;
    logic signed [31:0] y00, y01, y02, y03, y10, y11, y12, y13;
    logic signed [31:0] y20, y21, y22, y23, y30, y31, y32, y33;

    npu_top #(.DATA_W(8), .ACC_W(32)) u_dut (
        .clk(clk), .rst_n(rst_n), .start(start), .done(done),
        .w00(w00), .w01(w01), .w02(w02), .w03(w03),
        .w10(w10), .w11(w11), .w12(w12), .w13(w13),
        .w20(w20), .w21(w21), .w22(w22), .w23(w23),
        .w30(w30), .w31(w31), .w32(w32), .w33(w33),
        .x00(x00), .x01(x01), .x02(x02), .x03(x03),
        .x10(x10), .x11(x11), .x12(x12), .x13(x13),
        .x20(x20), .x21(x21), .x22(x22), .x23(x23),
        .x30(x30), .x31(x31), .x32(x32), .x33(x33),
        .y00(y00), .y01(y01), .y02(y02), .y03(y03),
        .y10(y10), .y11(y11), .y12(y12), .y13(y13),
        .y20(y20), .y21(y21), .y22(y22), .y23(y23),
        .y30(y30), .y31(y31), .y32(y32), .y33(y33)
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

    task automatic run_matmul_and_check(input string tag);
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        wait (done == 1);
        #1;
        $display("--- %s ---", tag);
        check(y00, 32'sd19, {tag, " Y[0][0]"});
        check(y01, 32'sd22, {tag, " Y[0][1]"});
        check(y02, 32'sd0,  {tag, " Y[0][2]"});
        check(y03, 32'sd0,  {tag, " Y[0][3]"});
        check(y10, 32'sd43, {tag, " Y[1][0]"});
        check(y11, 32'sd50, {tag, " Y[1][1]"});
        check(y12, 32'sd0,  {tag, " Y[1][2]"});
        check(y13, 32'sd0,  {tag, " Y[1][3]"});
        check(y20, 32'sd0,  {tag, " Y[2][0]"});
        check(y21, 32'sd0,  {tag, " Y[2][1]"});
        check(y22, 32'sd0,  {tag, " Y[2][2]"});
        check(y23, 32'sd0,  {tag, " Y[2][3]"});
        check(y30, 32'sd0,  {tag, " Y[3][0]"});
        check(y31, 32'sd0,  {tag, " Y[3][1]"});
        check(y32, 32'sd0,  {tag, " Y[3][2]"});
        check(y33, 32'sd0,  {tag, " Y[3][3]"});
        // Allow state to leave S_DONE
        @(negedge clk);
        @(negedge clk);
    endtask

    initial begin
        clk = 0; rst_n = 0; start = 0;
        w00 = 0; w01 = 0; w02 = 0; w03 = 0;
        w10 = 0; w11 = 0; w12 = 0; w13 = 0;
        w20 = 0; w21 = 0; w22 = 0; w23 = 0;
        w30 = 0; w31 = 0; w32 = 0; w33 = 0;
        x00 = 0; x01 = 0; x02 = 0; x03 = 0;
        x10 = 0; x11 = 0; x12 = 0; x13 = 0;
        x20 = 0; x21 = 0; x22 = 0; x23 = 0;
        x30 = 0; x31 = 0; x32 = 0; x33 = 0;

        #20 rst_n = 1;

        // --- Test 1: 2x2 matmul in the top-left corner (matches systolic test) ---
        w00 = 5; w01 = 6; w10 = 7; w11 = 8;
        x00 = 1; x01 = 2; x10 = 3; x11 = 4;
        run_matmul_and_check("test1");

        // --- Test 2: identity X -> Y should equal W ---
        w00 = 1; w01 = 2; w02 = 3; w03 = 4;
        w10 = 5; w11 = 6; w12 = 7; w13 = 8;
        w20 = 9; w21 = 10; w22 = 11; w23 = 12;
        w30 = 13; w31 = 14; w32 = 15; w33 = 16;
        x00 = 1; x01 = 0; x02 = 0; x03 = 0;
        x10 = 0; x11 = 1; x12 = 0; x13 = 0;
        x20 = 0; x21 = 0; x22 = 1; x23 = 0;
        x30 = 0; x31 = 0; x32 = 0; x33 = 1;
        // expected Y = W (row-major: 1..16)
        // But run_matmul_and_check checks test1 expectations... let's just verify manually
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        wait (done == 1);
        #1;
        $display("--- test2 (identity X -> Y == W) ---");
        check(y00, 32'sd1,  "test2 Y[0][0]");
        check(y01, 32'sd2,  "test2 Y[0][1]");
        check(y02, 32'sd3,  "test2 Y[0][2]");
        check(y03, 32'sd4,  "test2 Y[0][3]");
        check(y10, 32'sd5,  "test2 Y[1][0]");
        check(y11, 32'sd6,  "test2 Y[1][1]");
        check(y12, 32'sd7,  "test2 Y[1][2]");
        check(y13, 32'sd8,  "test2 Y[1][3]");
        check(y20, 32'sd9,  "test2 Y[2][0]");
        check(y21, 32'sd10, "test2 Y[2][1]");
        check(y22, 32'sd11, "test2 Y[2][2]");
        check(y23, 32'sd12, "test2 Y[2][3]");
        check(y30, 32'sd13, "test2 Y[3][0]");
        check(y31, 32'sd14, "test2 Y[3][1]");
        check(y32, 32'sd15, "test2 Y[3][2]");
        check(y33, 32'sd16, "test2 Y[3][3]");

        $display("NPU top tests complete.");
        $finish;
    end
endmodule
