`timescale 1ns/1ps

module tb_pe;
    logic              clk, rst_n;
    logic              load_w, valid_in, valid_out;
    logic signed [7:0] x_in, w_in, x_out;
    logic signed [31:0] ps_in, ps_out, y_out;

    pe #(.DATA_W(8), .ACC_W(32)) u_pe (
        .clk       (clk),
        .rst_n     (rst_n),
        .load_w    (load_w),
        .valid_in  (valid_in),
        .x_in      (x_in),
        .w_in      (w_in),
        .ps_in     (ps_in),
        .valid_out (valid_out),
        .x_out     (x_out),
        .ps_out    (ps_out),
        .y_out     (y_out)
    );

    always #5 clk = ~clk;

    task automatic check(input logic signed [31:0] got, input logic signed [31:0] exp, input string name);
        if (got !== exp)
            $display("FAIL %s: got %0d, expected %0d", name, got, exp);
        else
            $display("PASS %s = %0d", name, got);
    endtask

    task automatic set_weight(input logic signed [7:0] w);
        @(negedge clk); load_w = 1; w_in = w;
        @(posedge clk); #1; load_w = 0;
    endtask

    initial begin
        clk = 0; rst_n = 0; load_w = 0; valid_in = 0;
        x_in = 0; w_in = 0; ps_in = 0;

        #20 rst_n = 1;

        set_weight(3);
        @(negedge clk); valid_in = 1; x_in = 5; ps_in = 0;
        @(posedge clk); #1; valid_in = 0;
        check(y_out, 32'sd15, "PE 5*3");

        set_weight(-2);
        @(negedge clk); valid_in = 1; x_in = 7; ps_in = 100;
        @(posedge clk); #1; valid_in = 0;
        check(y_out, 32'sd86, "PE 7*(-2)+100");

        set_weight(127);
        @(negedge clk); valid_in = 1; x_in = 127; ps_in = 0;
        @(posedge clk); #1; valid_in = 0;
        check(y_out, 32'sd16129, "PE 127*127");

        set_weight(-128);
        @(negedge clk); valid_in = 1; x_in = -128; ps_in = 0;
        @(posedge clk); #1; valid_in = 0;
        check(y_out, 32'sd16384, "PE (-128)*(-128)");

        @(negedge clk); valid_in = 1; x_in = 42; ps_in = 0;
        @(posedge clk); #1; valid_in = 0;
        check(x_out, 32'sd42, "x_out pass-through");
        if (valid_out !== 1'b1)
            $display("FAIL valid_out not delayed");
        else
            $display("PASS valid_out = 1 after valid_in");

        $display("PE tests complete.");
        $finish;
    end
endmodule
