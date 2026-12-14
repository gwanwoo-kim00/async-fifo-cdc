`timescale 1ns/1ps

module async_fifo #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 4
) (
    input  logic                  wclk,
    input  logic                  wrst_n,
    input  logic                  winc,
    input  logic [DATA_WIDTH-1:0] wdata,
    output logic                  wfull,
    input  logic                  rclk,
    input  logic                  rrst_n,
    input  logic                  rinc,
    output logic [DATA_WIDTH-1:0] rdata,
    output logic                  rempty
);
    localparam DEPTH     = 1 << ADDR_WIDTH;
    localparam PTR_WIDTH = ADDR_WIDTH + 1;

    logic [PTR_WIDTH-1:0]  wbin;
    logic [PTR_WIDTH-1:0]  wbinnext;
    logic [PTR_WIDTH-1:0]  wgraynext;
    logic [PTR_WIDTH-1:0]  wptr;
    logic [ADDR_WIDTH-1:0] waddr;
    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] wq1_rptr;
    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] wq2_rptr;

    logic [PTR_WIDTH-1:0]  rbin;
    logic [PTR_WIDTH-1:0]  rbinnext;
    logic [PTR_WIDTH-1:0]  rgraynext;
    logic [PTR_WIDTH-1:0]  rptr;
    logic [ADDR_WIDTH-1:0] raddr;
    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] rq1_wptr;
    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] rq2_wptr;

    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    always_comb begin
        wbinnext  = wbin + (winc && !wfull);
        wgraynext = (wbinnext >> 1) ^ wbinnext;
    end

    always_ff @(posedge wclk, negedge wrst_n) begin
        if (!wrst_n) begin
            wbin <= 0;
            wptr <= 0;
        end else begin
            wbin <= wbinnext;
            wptr <= wgraynext;
        end
    end

    assign waddr = wbin[ADDR_WIDTH-1:0];

    always_ff @(posedge wclk, negedge wrst_n) begin
        if (!wrst_n) begin
            wq1_rptr <= 0;
            wq2_rptr <= 0;
        end else begin
            wq1_rptr <= rptr;
            wq2_rptr <= wq1_rptr;
        end
    end

    always_ff @(posedge wclk, negedge wrst_n) begin
        if (!wrst_n) begin
            wfull <= 0;
        end else begin
            wfull <= (wgraynext == {~wq2_rptr[PTR_WIDTH-1:PTR_WIDTH-2], wq2_rptr[PTR_WIDTH-3:0]});
        end
    end

    always_comb begin
        rbinnext  = rbin + (rinc && !rempty);
        rgraynext = (rbinnext >> 1) ^ rbinnext;
    end

    always_ff @(posedge rclk, negedge rrst_n) begin
        if (!rrst_n) begin
            rbin <= 0;
            rptr <= 0;
        end else begin
            rbin <= rbinnext;
            rptr <= rgraynext;
        end
    end

    assign raddr = rbin[ADDR_WIDTH-1:0];

    always_ff @(posedge rclk, negedge rrst_n) begin
        if (!rrst_n) begin
            rq1_wptr <= 0;
            rq2_wptr <= 0;
        end else begin
            rq1_wptr <= wptr;
            rq2_wptr <= rq1_wptr;
        end
    end

    always_ff @(posedge rclk, negedge rrst_n) begin
        if (!rrst_n) begin
            rempty <= 1;
        end else begin
            rempty <= (rgraynext == rq2_wptr);
        end
    end

    always_ff @(posedge wclk) begin
        if (winc && !wfull)
            mem[waddr] <= wdata;
    end

    assign rdata = mem[raddr];

endmodule
