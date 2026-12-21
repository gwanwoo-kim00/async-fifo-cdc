`timescale 1ns/1ps
module tb_top;
    import uvm_pkg::*;
    import fifo_pkg::*;
    `include "uvm_macros.svh"

    logic wclk = 0;
    logic rclk = 0;
    always #5 wclk = ~wclk;
    always #7 rclk = ~rclk;

    fifo_if vif (.wclk(wclk), .rclk(rclk));

    async_fifo #(.DATA_WIDTH(8), .ADDR_WIDTH(4)) dut (
        .wclk(wclk), .wrst_n(vif.wrst_n), .winc(vif.winc), .wdata(vif.wdata), .wfull(vif.wfull),
        .rclk(rclk), .rrst_n(vif.rrst_n), .rinc(vif.rinc), .rdata(vif.rdata), .rempty(vif.rempty)
    );

    initial begin
        vif.wrst_n = 0;
        vif.rrst_n = 0;
        vif.winc   = 0;
        vif.rinc   = 0;
        vif.wdata  = 0;
        #20;
        vif.wrst_n = 1;
        vif.rrst_n = 1;
    end

`ifdef DUMP_FSDB
    initial begin
        $fsdbDumpfile("fifo_uvm.fsdb");
        $fsdbDumpvars(0, tb_top);
    end
`endif

    initial begin
        uvm_config_db #(virtual fifo_if)::set(null, "*", "vif", vif);
        uvm_top.set_timeout(2ms, 1);
        run_test("fifo_random_test");
    end
endmodule
