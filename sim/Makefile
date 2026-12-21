# 사용법 (sim 폴더에서)
#   make comp                         컴파일
#   make run TEST=fifo_full_test SEED=3
#   make regress                      테스트 4개 x seed 5개 + 요약 (python3 regress.py)
#   make cov                          커버리지 리포트 (urg_report/dashboard.html)
#   make verdi                        파형 보기 (make comp DUMP=1 후 run)

TEST ?= fifo_random_test
SEED ?= 1
DUMP ?= 0

CM      = line+cond+tgl+branch+assert
SRCS    = ../rtl/async_fifo.sv \
          ../tb/uvm/fifo_if.sv \
          ../tb/uvm/fifo_sva.sv \
          ../tb/uvm/fifo_pkg.sv \
          ../tb/uvm/tb_top.sv
DEFINES = $(if $(filter 1,$(DUMP)),+define+DUMP_FSDB,)

comp:
	vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
	    -debug_access+all -kdb $(DEFINES) \
	    -cm $(CM) -cm_hier cm_hier.cfg \
	    -top tb_top $(SRCS) -l comp.log

run:
	mkdir -p log
	./simv +UVM_TESTNAME=$(TEST) +ntb_random_seed=$(SEED) \
	    -cm $(CM) -cm_name $(TEST)_$(SEED) -l log/$(TEST)_$(SEED).log

regress:
	python3 regress.py

cov:
	urg -dir simv.vdb -format both -report urg_report

verdi:
	verdi -ssf fifo_uvm.fsdb &

clean:
	rm -rf simv simv.daidir csrc simv.vdb urg_report log *.log *.key *.fsdb verdiLog novas.*

.PHONY: comp run regress cov verdi clean
