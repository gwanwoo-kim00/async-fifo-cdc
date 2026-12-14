`timescale 1ns/1ps

module fifo_top (
    input  logic        clk,
    input  logic        btnC,
    output logic [15:0] led
);
    logic wclk, rclk, locked;

    clk_wiz_0 u_clk (
        .clk_in1  (clk),
        .reset    (btnC),
        .clk_out1 (wclk),
        .clk_out2 (rclk),
        .locked   (locked)
    );

    logic wrst_n, rrst_n;
    reset_sync u_wrst (.clk(wclk), .arst_n(locked & ~btnC), .rst_n(wrst_n));
    reset_sync u_rrst (.clk(rclk), .arst_n(locked & ~btnC), .rst_n(rrst_n));

    logic       winc, wfull;
    logic [7:0] wdata;
    logic       rinc, rempty;
    logic [7:0] rdata;

    async_fifo #(.DATA_WIDTH(8), .ADDR_WIDTH(4)) u_fifo (
        .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull),
        .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata), .rempty(rempty)
    );

    logic [15:0] wlfsr;
    always_ff @(posedge wclk, negedge wrst_n) begin
        if (!wrst_n) begin
            wlfsr <= 16'hACE1;
            wdata <= 8'd0;
        end else begin
            wlfsr <= {wlfsr[14:0], wlfsr[15] ^ wlfsr[13] ^ wlfsr[12] ^ wlfsr[10]};
            if (winc && !wfull) wdata <= wdata + 8'd1;
        end
    end
    assign winc = wlfsr[0];

    logic [15:0] rlfsr;
    logic [7:0]  rexp;
    logic [31:0] rcount;
    logic        err;
    always_ff @(posedge rclk, negedge rrst_n) begin
        if (!rrst_n) begin
            rlfsr  <= 16'h1D2C;
            rexp   <= 8'd0;
            rcount <= 32'd0;
            err    <= 1'b0;
        end else begin
            rlfsr <= {rlfsr[14:0], rlfsr[15] ^ rlfsr[13] ^ rlfsr[12] ^ rlfsr[10]};
            if (rinc && !rempty) begin
                if (rdata != rexp) err <= 1'b1;
                rexp   <= rexp + 8'd1;
                rcount <= rcount + 32'd1;
            end
        end
    end
    assign rinc = rlfsr[0] | rlfsr[1];

    assign led[7:0]   = rcount[31:24];
    assign led[11:8]  = 4'b0000;
    assign led[12]    = locked;
    assign led[13]    = wfull;
    assign led[14]    = rempty;
    assign led[15]    = err;
endmodule
