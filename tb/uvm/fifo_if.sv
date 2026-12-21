`timescale 1ns/1ps
interface fifo_if #(parameter DATA_WIDTH = 8) (input logic wclk, input logic rclk);
    logic                  wrst_n;
    logic                  rrst_n;
    logic                  winc;
    logic [DATA_WIDTH-1:0] wdata;
    logic                  wfull;
    logic                  rinc;
    logic [DATA_WIDTH-1:0] rdata;
    logic                  rempty;
endinterface
