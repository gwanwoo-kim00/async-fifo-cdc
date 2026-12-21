`timescale 1ns/1ps
module fifo_sva #(parameter PTR_WIDTH = 5) (
    input logic                 wclk,
    input logic                 rclk,
    input logic                 wrst_n,
    input logic                 rrst_n,
    input logic                 wfull,
    input logic                 rempty,
    input logic [PTR_WIDTH-1:0] wbin,
    input logic [PTR_WIDTH-1:0] rbin,
    input logic [PTR_WIDTH-1:0] wptr,
    input logic [PTR_WIDTH-1:0] rptr
);
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    a_full_hold: assert property (@(posedge wclk) disable iff (!wrst_n) wfull |=> $stable(wbin))
        else `uvm_error("SVA", "write pointer moved while full")

    a_empty_hold: assert property (@(posedge rclk) disable iff (!rrst_n) rempty |=> $stable(rbin))
        else `uvm_error("SVA", "read pointer moved while empty")

    a_wgray_1bit: assert property (@(posedge wclk) disable iff (!wrst_n) $countones(wptr ^ $past(wptr)) <= 1)
        else `uvm_error("SVA", "wptr changed more than 1 bit")

    a_rgray_1bit: assert property (@(posedge rclk) disable iff (!rrst_n) $countones(rptr ^ $past(rptr)) <= 1)
        else `uvm_error("SVA", "rptr changed more than 1 bit")

    a_empty_after_reset: assert property (@(posedge rclk) $rose(rrst_n) |-> rempty)
        else `uvm_error("SVA", "not empty after reset")
endmodule

bind async_fifo fifo_sva u_sva (
    .wclk(wclk), .rclk(rclk), .wrst_n(wrst_n), .rrst_n(rrst_n),
    .wfull(wfull), .rempty(rempty),
    .wbin(wbin), .rbin(rbin), .wptr(wptr), .rptr(rptr)
);
