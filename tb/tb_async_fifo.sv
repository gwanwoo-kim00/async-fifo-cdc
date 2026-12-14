`timescale 1ns/1ps
module tb_async_fifo;
    logic wclk = 0, rclk = 0;
    logic wrst_n = 0, rrst_n = 0;
    logic winc = 0, rinc = 0;
    logic [7:0] wdata = 0;
    logic [7:0] rdata;
    logic wfull, rempty;

    logic [7:0] exp_q[$];
    int n_write = 0, n_read = 0, errors = 0;
    int full_cnt = 0, empty_cnt = 0;
    int w_rate, r_rate;
    bit w_done;

    async_fifo dut (.*);

    always #5 wclk = ~wclk;
    always #7 rclk = ~rclk;

    always @(posedge wclk) begin
        if (wrst_n && winc && !wfull) begin
            exp_q.push_back(wdata);
            n_write++;
        end
        if (wrst_n && wfull) full_cnt++;
    end

    always @(posedge rclk) begin
        if (rrst_n && rinc && !rempty) begin
            logic [7:0] exp;
            exp = exp_q.pop_front();
            if (rdata !== exp) begin
                $display("[%0t] ERROR: read %h, expected %h", $time, rdata, exp);
                errors++;
            end
            n_read++;
        end
        if (rrst_n && rempty) empty_cnt++;
    end


    property p_full_hold;
        @(posedge wclk) disable iff (!wrst_n)
        wfull |=> $stable(dut.wbin);
    endproperty
    a_full_hold: assert property (p_full_hold)
        else begin $display("[%0t] SVA FAIL: write pointer moved while full", $time); errors++; end

    property p_empty_hold;
        @(posedge rclk) disable iff (!rrst_n)
        rempty |=> $stable(dut.rbin);
    endproperty
    a_empty_hold: assert property (p_empty_hold)
        else begin $display("[%0t] SVA FAIL: read pointer moved while empty", $time); errors++; end

    property p_wgray_1bit;
        @(posedge wclk) disable iff (!wrst_n)
        $countones(dut.wptr ^ $past(dut.wptr)) <= 1;
    endproperty
    a_wgray_1bit: assert property (p_wgray_1bit)
        else begin $display("[%0t] SVA FAIL: wptr changed more than 1 bit", $time); errors++; end

    property p_rgray_1bit;
        @(posedge rclk) disable iff (!rrst_n)
        $countones(dut.rptr ^ $past(dut.rptr)) <= 1;
    endproperty
    a_rgray_1bit: assert property (p_rgray_1bit)
        else begin $display("[%0t] SVA FAIL: rptr changed more than 1 bit", $time); errors++; end

    property p_empty_after_reset;
        @(posedge rclk) $rose(rrst_n) |-> rempty;
    endproperty
    a_empty_after_reset: assert property (p_empty_after_reset)
        else begin $display("[%0t] SVA FAIL: not empty after reset", $time); errors++; end

    task automatic run_phase(input int n, input int wr, input int rr);
        int target;
        target = n_write + n;
        w_rate = wr;
        r_rate = rr;
        w_done = 0;
        fork
            begin
                while (n_write < target) begin
                    @(negedge wclk);
                    winc  = ($urandom_range(0, 99) < w_rate) && (n_write < target);
                    wdata = $urandom;
                end
                @(negedge wclk);
                winc   = 0;
                w_done = 1;
            end
            begin
                while (!w_done || n_read < n_write) begin
                    @(negedge rclk);
                    rinc = ($urandom_range(0, 99) < r_rate);
                end
                @(negedge rclk);
                rinc = 0;
            end
        join
    endtask

    initial begin
        #1ms;
        $display("TIMEOUT: writes=%0d reads=%0d errors=%0d", n_write, n_read, errors);
        $display("TEST FAILED");
        $finish;
    end

    initial begin
        #20;
        wrst_n = 1;
        rrst_n = 1;

        run_phase(500, 80, 40);
        run_phase(500, 30, 90);

        $display("writes=%0d reads=%0d errors=%0d", n_write, n_read, errors);
        $display("full cycles=%0d empty cycles=%0d", full_cnt, empty_cnt);
        if (errors == 0 && n_write == n_read) $display("TEST PASSED");
        else                                  $display("TEST FAILED");
        $finish;
    end
endmodule
