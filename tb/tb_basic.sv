`timescale 1ns/1ps
module tb_basic;
    logic wclk = 0, rclk = 0;
    logic wrst_n = 0, rrst_n = 0;
    logic winc = 0, rinc = 0;
    logic [7:0] wdata = 0;
    logic [7:0] rdata;
    logic wfull, rempty;

    int errors = 0;

    async_fifo dut (.*);

    always #5 wclk = ~wclk;
    always #7 rclk = ~rclk;

    task automatic check(input string name, input logic [7:0] actual, input logic [7:0] expected);
        if (actual !== expected) begin
            $display("[%0t] FAIL %s: actual %h, expected %h", $time, name, actual, expected);
            errors++;
        end else begin
            $display("[%0t] ok   %s: %h", $time, name, actual);
        end
    endtask

    task automatic write_one(input logic [7:0] d);
        @(negedge wclk);
        winc  = 1;
        wdata = d;
        @(negedge wclk);
        winc = 0;
    endtask

    task automatic read_one(input logic [7:0] expected);
        @(negedge rclk);
        check("rempty before read", rempty, 0);
        check("rdata", rdata, expected);
        rinc = 1;
        @(negedge rclk);
        rinc = 0;
    endtask

    initial begin
        #100us;
        $display("TIMEOUT");
        $display("TEST FAILED");
        $finish;
    end

    initial begin
        #20;
        check("reset rempty", rempty, 1);
        check("reset wfull", wfull, 0);
        wrst_n = 1;
        rrst_n = 1;

        write_one(8'h11);
        write_one(8'h22);
        write_one(8'h33);
        repeat (4) @(negedge rclk);
        read_one(8'h11);
        read_one(8'h22);
        read_one(8'h33);
        check("empty after 3 reads", rempty, 1);
        repeat (4) @(negedge wclk);

        for (int i = 0; i < 16; i++) write_one(8'hA0 + i);
        check("full after 16 writes", wfull, 1);
        write_one(8'hFF);
        write_one(8'hFF);
        check("still full", wfull, 1);

        repeat (4) @(negedge rclk);
        for (int i = 0; i < 16; i++) read_one(8'hA0 + i);
        check("empty after 16 reads", rempty, 1);

        if (errors == 0) $display("TEST PASSED");
        else             $display("TEST FAILED: errors=%0d", errors);
        $finish;
    end
endmodule
