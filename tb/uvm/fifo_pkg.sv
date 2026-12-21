`timescale 1ns/1ps
package fifo_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // ------------------------------------------------------------
    // transactions
    // ------------------------------------------------------------
    class wr_item extends uvm_sequence_item;
        rand bit [7:0]    data;
        int unsigned      delay;
        `uvm_object_utils_begin(wr_item)
            `uvm_field_int(data,  UVM_ALL_ON)
            `uvm_field_int(delay, UVM_ALL_ON | UVM_DEC)
        `uvm_object_utils_end
        function new(string name = "wr_item");
            super.new(name);
        endfunction
    endclass

    class rd_item extends uvm_sequence_item;
        bit [7:0]         data;
        int unsigned      delay;
        `uvm_object_utils_begin(rd_item)
            `uvm_field_int(data,  UVM_ALL_ON)
            `uvm_field_int(delay, UVM_ALL_ON | UVM_DEC)
        `uvm_object_utils_end
        function new(string name = "rd_item");
            super.new(name);
        endfunction
    endclass

    typedef uvm_sequencer #(wr_item) wr_sequencer;
    typedef uvm_sequencer #(rd_item) rd_sequencer;

    // ------------------------------------------------------------
    // sequences
    // rate: 매 클럭 요청할 확률(%). delay = 요청 전 쉬는 클럭 수
    // ------------------------------------------------------------
    class wr_seq extends uvm_sequence #(wr_item);
        `uvm_object_utils(wr_seq)
        int unsigned n    = 100;
        int unsigned rate = 50;
        function new(string name = "wr_seq");
            super.new(name);
        endfunction
        task body();
            repeat (n) begin
                req = wr_item::type_id::create("req");
                start_item(req);
                if (!req.randomize()) `uvm_fatal("RAND", "wr_item randomize failed")
                req.delay = 0;
                while ($urandom_range(0, 99) >= rate) req.delay++;
                finish_item(req);
            end
        endtask
    endclass

    class rd_seq extends uvm_sequence #(rd_item);
        `uvm_object_utils(rd_seq)
        int unsigned n    = 100;
        int unsigned rate = 50;
        function new(string name = "rd_seq");
            super.new(name);
        endfunction
        task body();
            repeat (n) begin
                req = rd_item::type_id::create("req");
                start_item(req);
                req.delay = 0;
                while ($urandom_range(0, 99) >= rate) req.delay++;
                finish_item(req);
            end
        endtask
    endclass

    // ------------------------------------------------------------
    // drivers: negedge에서 구동, 받아들여질 때까지(full/empty가 아닐 때까지) 요청 유지
    // ------------------------------------------------------------
    class wr_driver extends uvm_driver #(wr_item);
        `uvm_component_utils(wr_driver)
        virtual fifo_if vif;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db #(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "vif not set")
        endfunction
        task run_phase(uvm_phase phase);
            vif.winc  = 0;
            vif.wdata = 0;
            wait (vif.wrst_n === 1'b1);
            forever begin
                seq_item_port.try_next_item(req);
                if (req == null) begin
                    @(negedge vif.wclk);
                    vif.winc = 0;
                    seq_item_port.get_next_item(req);
                end
                repeat (req.delay) begin
                    @(negedge vif.wclk);
                    vif.winc = 0;
                end
                @(negedge vif.wclk);
                vif.winc  = 1;
                vif.wdata = req.data;
                do @(posedge vif.wclk); while (vif.wfull);
                seq_item_port.item_done();
            end
        endtask
    endclass

    class rd_driver extends uvm_driver #(rd_item);
        `uvm_component_utils(rd_driver)
        virtual fifo_if vif;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db #(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "vif not set")
        endfunction
        task run_phase(uvm_phase phase);
            vif.rinc = 0;
            wait (vif.rrst_n === 1'b1);
            forever begin
                seq_item_port.try_next_item(req);
                if (req == null) begin
                    @(negedge vif.rclk);
                    vif.rinc = 0;
                    seq_item_port.get_next_item(req);
                end
                repeat (req.delay) begin
                    @(negedge vif.rclk);
                    vif.rinc = 0;
                end
                @(negedge vif.rclk);
                vif.rinc = 1;
                do @(posedge vif.rclk); while (vif.rempty);
                seq_item_port.item_done();
            end
        endtask
    endclass

    // ------------------------------------------------------------
    // monitors + functional coverage
    // ------------------------------------------------------------
    class wr_monitor extends uvm_monitor;
        `uvm_component_utils(wr_monitor)
        virtual fifo_if vif;
        uvm_analysis_port #(wr_item) ap;
        int unsigned n_acc;
        int unsigned full_cycles;
        bit          full_now;
        bit          attempt;
        bit [3:0]    addr;
        bit          lap;
        bit [7:0]    data;

        covergroup cg_state;
            cp_full: coverpoint full_now {
                bins enter_full = (0 => 1);
                bins leave_full = (1 => 0);
            }
            cp_blocked: coverpoint attempt iff (full_now) {
                bins write_while_full = {1};
            }
        endgroup

        covergroup cg_write;
            cp_addr: coverpoint addr;
            cp_lap:  coverpoint lap;
            cx_wrap: cross cp_addr, cp_lap;
            cp_data: coverpoint data {
                bins zero = {8'h00};
                bins ones = {8'hFF};
                bins mid  = {[8'h01:8'hFE]};
            }
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            cg_state = new();
            cg_write = new();
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db #(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "vif not set")
        endfunction
        task run_phase(uvm_phase phase);
            wr_item t;
            forever begin
                @(posedge vif.wclk);
                if (vif.wrst_n !== 1'b1) continue;
                full_now = vif.wfull;
                attempt  = vif.winc;
                if (full_now) full_cycles++;
                cg_state.sample();
                if (vif.winc && !vif.wfull) begin
                    addr = n_acc[3:0];
                    lap  = n_acc[4];
                    data = vif.wdata;
                    cg_write.sample();
                    t = wr_item::type_id::create("t");
                    t.data = vif.wdata;
                    ap.write(t);
                    n_acc++;
                end
            end
        endtask
        function void report_phase(uvm_phase phase);
            `uvm_info("WR_MON", $sformatf("writes=%0d full_cycles=%0d  cov: state %.1f%%, write %.1f%%",
                n_acc, full_cycles, cg_state.get_coverage(), cg_write.get_coverage()), UVM_NONE)
        endfunction
    endclass

    class rd_monitor extends uvm_monitor;
        `uvm_component_utils(rd_monitor)
        virtual fifo_if vif;
        uvm_analysis_port #(rd_item) ap;
        int unsigned n_acc;
        int unsigned empty_cycles;
        bit          empty_now;
        bit          attempt;
        bit [3:0]    addr;
        bit          lap;

        covergroup cg_state;
            cp_empty: coverpoint empty_now {
                bins enter_empty = (0 => 1);
                bins leave_empty = (1 => 0);
            }
            cp_blocked: coverpoint attempt iff (empty_now) {
                bins read_while_empty = {1};
            }
        endgroup

        covergroup cg_read;
            cp_addr: coverpoint addr;
            cp_lap:  coverpoint lap;
            cx_wrap: cross cp_addr, cp_lap;
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            cg_state = new();
            cg_read  = new();
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db #(virtual fifo_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "vif not set")
        endfunction
        task run_phase(uvm_phase phase);
            rd_item t;
            forever begin
                @(posedge vif.rclk);
                if (vif.rrst_n !== 1'b1) continue;
                empty_now = vif.rempty;
                attempt   = vif.rinc;
                if (empty_now) empty_cycles++;
                cg_state.sample();
                if (vif.rinc && !vif.rempty) begin
                    addr = n_acc[3:0];
                    lap  = n_acc[4];
                    cg_read.sample();
                    t = rd_item::type_id::create("t");
                    t.data = vif.rdata;
                    ap.write(t);
                    n_acc++;
                end
            end
        endtask
        function void report_phase(uvm_phase phase);
            `uvm_info("RD_MON", $sformatf("reads=%0d empty_cycles=%0d  cov: state %.1f%%, read %.1f%%",
                n_acc, empty_cycles, cg_state.get_coverage(), cg_read.get_coverage()), UVM_NONE)
        endfunction
    endclass

    // ------------------------------------------------------------
    // agents
    // ------------------------------------------------------------
    class wr_agent extends uvm_agent;
        `uvm_component_utils(wr_agent)
        wr_sequencer sqr;
        wr_driver    drv;
        wr_monitor   mon;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sqr = wr_sequencer::type_id::create("sqr", this);
            drv = wr_driver::type_id::create("drv", this);
            mon = wr_monitor::type_id::create("mon", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

    class rd_agent extends uvm_agent;
        `uvm_component_utils(rd_agent)
        rd_sequencer sqr;
        rd_driver    drv;
        rd_monitor   mon;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sqr = rd_sequencer::type_id::create("sqr", this);
            drv = rd_driver::type_id::create("drv", this);
            mon = rd_monitor::type_id::create("mon", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

    // ------------------------------------------------------------
    // scoreboard: 쓴 순서대로 읽히는지 비교
    // ------------------------------------------------------------
    `uvm_analysis_imp_decl(_wr)
    `uvm_analysis_imp_decl(_rd)

    class fifo_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(fifo_scoreboard)
        uvm_analysis_imp_wr #(wr_item, fifo_scoreboard) wr_imp;
        uvm_analysis_imp_rd #(rd_item, fifo_scoreboard) rd_imp;
        bit [7:0]    exp_q[$];
        int unsigned n_match;
        int unsigned n_err;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            wr_imp = new("wr_imp", this);
            rd_imp = new("rd_imp", this);
        endfunction
        function void write_wr(wr_item t);
            exp_q.push_back(t.data);
        endfunction
        function void write_rd(rd_item t);
            bit [7:0] exp;
            if (exp_q.size() == 0) begin
                `uvm_error("SB", $sformatf("read %h but nothing was written", t.data))
                n_err++;
                return;
            end
            exp = exp_q.pop_front();
            if (t.data !== exp) begin
                `uvm_error("SB", $sformatf("read %h, expected %h", t.data, exp))
                n_err++;
            end else begin
                n_match++;
            end
        endfunction
        function void check_phase(uvm_phase phase);
            if (exp_q.size() != 0)
                `uvm_error("SB", $sformatf("%0d entries written but never read", exp_q.size()))
        endfunction
        function void report_phase(uvm_phase phase);
            `uvm_info("SB", $sformatf("match=%0d mismatch=%0d", n_match, n_err), UVM_NONE)
        endfunction
    endclass

    // ------------------------------------------------------------
    // env
    // ------------------------------------------------------------
    class fifo_env extends uvm_env;
        `uvm_component_utils(fifo_env)
        wr_agent        wr_agt;
        rd_agent        rd_agt;
        fifo_scoreboard sb;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            wr_agt = wr_agent::type_id::create("wr_agt", this);
            rd_agt = rd_agent::type_id::create("rd_agt", this);
            sb     = fifo_scoreboard::type_id::create("sb", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            wr_agt.mon.ap.connect(sb.wr_imp);
            rd_agt.mon.ap.connect(sb.rd_imp);
        endfunction
    endclass

    // ------------------------------------------------------------
    // tests
    // ------------------------------------------------------------
    class fifo_base_test extends uvm_test;
        `uvm_component_utils(fifo_base_test)
        fifo_env env;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            env = fifo_env::type_id::create("env", this);
        endfunction

        // 쓰기 n개와 읽기 n개를 동시에 실행
        task run_pair(int unsigned n, int unsigned w_rate, int unsigned r_rate, time rd_start = 0);
            wr_seq ws;
            rd_seq rs;
            ws = wr_seq::type_id::create("ws");
            rs = rd_seq::type_id::create("rs");
            ws.n = n; ws.rate = w_rate;
            rs.n = n; rs.rate = r_rate;
            fork
                ws.start(env.wr_agt.sqr);
                begin
                    #(rd_start);
                    rs.start(env.rd_agt.sqr);
                end
            join
        endtask

        task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            run_body();
            #200ns;
            phase.drop_objection(this);
        endtask

        virtual task run_body();
        endtask

        function void report_phase(uvm_phase phase);
            uvm_report_server rs = uvm_report_server::get_server();
            if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0)
                `uvm_info("RESULT", "TEST PASSED", UVM_NONE)
            else
                `uvm_info("RESULT", "TEST FAILED", UVM_NONE)
        endfunction
    endclass

    // 3개 쓰고 3개 읽기
    class fifo_basic_test extends fifo_base_test;
        `uvm_component_utils(fifo_basic_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_body();
            run_pair(3, 100, 100, 200ns);
        endtask
    endclass

    // 읽기를 늦게 시작해서 가득 찬 상태에서 쓰기 시도
    class fifo_full_test extends fifo_base_test;
        `uvm_component_utils(fifo_full_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_body();
            run_pair(40, 100, 50, 2us);
        endtask
    endclass

    // 쓰기를 늦게 시작해서 빈 상태에서 읽기 시도
    class fifo_empty_test extends fifo_base_test;
        `uvm_component_utils(fifo_empty_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_body();
            rd_seq rs;
            wr_seq ws;
            rs = rd_seq::type_id::create("rs");
            ws = wr_seq::type_id::create("ws");
            rs.n = 40; rs.rate = 100;
            ws.n = 40; ws.rate = 50;
            fork
                rs.start(env.rd_agt.sqr);
                begin
                    #2us;
                    ws.start(env.wr_agt.sqr);
                end
            join
        endtask
    endclass

    // 기존 tb와 같은 두 구간: 주로 가득 찬 상태 / 주로 빈 상태
    class fifo_random_test extends fifo_base_test;
        `uvm_component_utils(fifo_random_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_body();
            run_pair(500, 80, 40);
            run_pair(500, 30, 90);
        endtask
    endclass

endpackage
