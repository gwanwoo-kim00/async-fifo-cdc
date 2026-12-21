# Asynchronous FIFO

서로 다른 클럭으로 동작하는 쓰기 쪽과 읽기 쪽 사이에서 데이터를 안전하게 넘기는 비동기 FIFO를 SystemVerilog로 설계하고 검증한 프로젝트입니다. Gray 코드 포인터와 2단 플립플롭 동기화기로 CDC(Clock Domain Crossing)를 처리했고, 랜덤 테스트와 SVA로 검증한 뒤 Basys3 보드에 구현했습니다.

- 언어: SystemVerilog
- 툴: Vivado 2020.2 (xsim, 합성/구현), Synopsys VCS / Verdi (UVM 테스트벤치, 커버리지)
- 보드: Digilent Basys3 (xc7a35tcpg236-1)
- 구조 참고: Clifford E. Cummings, "Simulation and Synthesis Techniques for Asynchronous FIFO Design", SNUG 2002

## 인터페이스

| 신호 | 방향 | 도메인 | 설명 |
|---|---|---|---|
| wclk, wrst_n | in | 쓰기 | 쓰기 클럭, 비동기 리셋(active low) |
| winc | in | 쓰기 | 쓰기 요청 |
| wdata[7:0] | in | 쓰기 | 쓸 데이터 |
| wfull | out | 쓰기 | 가득 참 |
| rclk, rrst_n | in | 읽기 | 읽기 클럭, 비동기 리셋(active low) |
| rinc | in | 읽기 | 읽기 요청 |
| rdata[7:0] | out | 읽기 | 맨 앞 데이터 (rempty가 0이면 유효) |
| rempty | out | 읽기 | 비어 있음 |

파라미터: `DATA_WIDTH = 8`, `ADDR_WIDTH = 4` (깊이 16)

## 구조

![RTL schematic](docs/rtl_schematic.png)

- 쓰기 쪽: 다음 포인터 계산(binary +1, Gray 변환) → 포인터 레지스터(wbin, wptr) → full 판단
- 읽기 쪽: 같은 구조로 rbin, rptr → empty 판단
- 동기화기: 상대 도메인의 Gray 포인터를 자기 클럭으로 2단 FF를 거쳐 받음 (rptr → wq1_rptr → wq2_rptr, wptr → rq1_wptr → rq2_wptr)
- 메모리: 16 x 8bit, 쓰기 클럭으로 쓰고 읽기 주소로 바로 출력. 리셋을 넣지 않아 LUT RAM(RAM32M)으로 합성됨

## 동작 원리

**포인터 폭.** 주소는 4비트지만 포인터는 5비트(`PTR_WIDTH = ADDR_WIDTH + 1`)입니다. 맨 위 비트는 몇 바퀴째인지를 나타내서, 두 포인터의 아래 4비트가 같을 때 비었는지(맨 위 비트도 같음) 찼는지(맨 위 비트만 다름)를 구분합니다.

**Gray 코드.** 다른 클럭 도메인으로 넘기는 포인터는 Gray 코드(`(bin >> 1) ^ bin`)로 바꿔서 보냅니다. 값이 1 늘 때 1비트만 바뀌므로, 바뀌는 순간에 읽혀도 이전 값이나 새 값 둘 중 하나로만 읽힙니다. binary는 7 → 8처럼 여러 비트가 동시에 바뀌어 엉뚱한 값으로 읽힐 수 있습니다.

**2단 동기화기.** 첫 번째 FF가 메타스테이블이 되더라도 한 클럭 동안 안정될 시간을 두고 두 번째 FF에서 받습니다. 동기화기 레지스터에는 `ASYNC_REG` 속성을 붙였습니다.

**full / empty.** 다음 포인터 값(next)으로 비교해서 레지스터에 저장하므로, 포인터가 바뀌는 엣지에서 플래그도 함께 바뀝니다.

```systemverilog
rempty <= (rgraynext == rq2_wptr);
wfull  <= (wgraynext == {~wq2_rptr[PTR_WIDTH-1:PTR_WIDTH-2], wq2_rptr[PTR_WIDTH-3:0]});
```

full은 Gray 코드에서 "한 바퀴 차이"가 위 2비트 반전으로 나타나는 점을 이용합니다. 예를 들어 읽기 0(Gray 00000), 쓰기 16(Gray 11000)이면 읽기 포인터의 위 2비트를 뒤집은 값과 같아져 full이 됩니다.

동기화된 상대 포인터는 2클럭 늦은 값이라 플래그가 늦게 풀릴 수 있지만, 늦게 풀리는 쪽으로만 틀리기 때문에 넘침(overflow)이나 빈 데이터 읽기(underflow)는 생기지 않습니다.

![CDC sync](docs/wave_cdc_sync.png)

wptr가 00000 → 00001 → 00011 → 00010으로 1비트씩 바뀌고, 읽기 클럭으로 rq1_wptr, rq2_wptr 순서로 따라간 뒤 rempty가 내려갑니다.

## 검증

### 테스트벤치 구성

- 클럭: 쓰기 10ns, 읽기 14ns
- 드라이버: negedge에서 winc / rinc를 확률에 따라 랜덤으로 인가
- 모니터 + 스코어보드: posedge에서 실제로 쓰기가 받아들여지면 큐에 넣고, 읽기가 되면 큐에서 꺼내 rdata와 비교
- 타임아웃: 1ms 안에 끝나지 않으면 실패 처리
- SVA 5개 (아래)

### 시나리오와 결과

| 시나리오 | 내용 | 결과 |
|---|---|---|
| 리셋 | 리셋 후 empty=1, full=0 | PASS |
| 기본 동작 | 3개 쓰고 3개 읽기 | 11, 22, 33 순서대로 읽힘 |
| 가득 채우기 | 16개 쓴 뒤 full 확인, full 상태에서 쓰기 시도 | full=1, 포인터 유지, PASS |
| 다 비우기 | 16개를 순서대로 읽은 뒤 empty 확인 | PASS |
| 랜덤 1구간 | 쓰기 80%, 읽기 40% (주로 가득 찬 상태) | 아래 |
| 랜덤 2구간 | 쓰기 30%, 읽기 90% (주로 빈 상태) | 아래 |

```
writes=1000 reads=1000 errors=0
full cycles=1160 empty cycles=638
TEST PASSED
```

가득 찬 상태 1,160클럭, 빈 상태 638클럭으로 두 경계 조건이 모두 충분히 발생했습니다.

![full block](docs/wave_full_block.png)

16번째 쓰기에서 wfull이 1이 되고, 이후 winc=1, wdata=ff를 줘도 wbin이 16에서 움직이지 않습니다.

![random full](docs/wave_random_full.png)
![random empty](docs/wave_random_empty.png)

### SVA

| 이름 | 규칙 |
|---|---|
| a_full_hold | full이면 다음 클럭에 쓰기 포인터가 그대로 |
| a_empty_hold | empty면 다음 클럭에 읽기 포인터가 그대로 |
| a_wgray_1bit / a_rgray_1bit | Gray 포인터는 한 클럭에 1비트 이하로만 변화 |
| a_empty_after_reset | 리셋 해제 직후 empty |

### 버그 주입

RTL에 버그를 하나씩 넣어 테스트벤치가 검출하는지 확인했습니다.

| 버그 | 변경 | 검출 |
|---|---|---|
| full 비교 오류 | `wfull <= (wgraynext == wq2_rptr);` | 스코어보드 (데이터 불일치, 타임아웃) |
| full 무시 | `wbinnext = wbin + winc;` | SVA a_full_hold + 스코어보드 |
| 리셋 시 empty=0 | `rempty <= 0;` (리셋 값) | SVA a_empty_after_reset만 검출 |

```
[357000] ERROR: read 94, expected 26
...
TIMEOUT: writes=49 reads=17 errors=11
TEST FAILED
```

```
[21000] SVA FAIL: not empty after reset
writes=1000 reads=1000 errors=1
TEST FAILED
```

세 번째 버그는 데이터가 하나도 틀리지 않아서 스코어보드만으로는 통과했고, SVA로만 검출됐습니다.

![bug full ignored](docs/wave_bug_full_ignored.png)

full 무시 버그: wfull=1인데 wbin이 계속 증가하고, 테스트벤치 카운트(n_write)와 어긋나기 시작합니다.

## UVM 테스트벤치

위 테스트벤치와 별도로, 같은 DUT를 UVM 환경으로 다시 검증하고 코드·기능 커버리지를 측정했습니다.

- 시뮬레이터: Synopsys VCS W-2024.09 (UVM 1.2), Verdi, urg
- 파일: `tb/uvm/`, 실행: `sim/Makefile`, `sim/regress.py`

### 구조

| 구성 요소 | 내용 |
|---|---|
| wr_agent (wclk) | sequence → driver: negedge에서 winc/wdata 구동, wfull이면 받아들여질 때까지 요청 유지 → monitor: posedge에서 실제 쓰기만 전달 |
| rd_agent (rclk) | driver: rinc 구동, rempty면 유지 → monitor: 실제 읽기 시 rdata 전달 |
| scoreboard | 쓰기 순서대로 큐에 저장, 읽을 때 비교, 종료 시 큐에 남은 값 확인 |
| SVA | 위 5개를 `bind`로 DUT에 연결, 실패 시 `uvm_error` |
| covergroup | full/empty 진입·해제, full 중 쓰기 시도, empty 중 읽기 시도, 주소 16칸 × 바퀴(lap) cross(포인터 랩어라운드), 데이터 00/FF/그 외 |

클럭 도메인마다 agent를 따로 두어, 쓰기와 읽기가 서로 다른 클럭에서 독립적으로 요청을 넣습니다. sequence의 rate는 매 클럭 요청할 확률(%)로, 위 테스트벤치의 쓰기·읽기 확률과 같은 의미입니다.

### 테스트

| 테스트 | 내용 |
|---|---|
| fifo_basic_test | 3개 쓰고 3개 읽기 |
| fifo_full_test | 읽기를 2us 늦게 시작 → 가득 찬 상태에서 쓰기 시도 |
| fifo_empty_test | 쓰기를 2us 늦게 시작 → 빈 상태에서 읽기 시도 |
| fifo_random_test | 쓰기 80% / 읽기 40% 500개 + 쓰기 30% / 읽기 90% 500개 |

### 회귀 결과 (테스트 4개 × seed 5개)

![regress](docs/uvm_regress.png)

- 20 / 20 PASS, mismatch 0, UVM_ERROR 0
- fifo_random_test: 쓰기·읽기 1,000개 모두 일치, 가득 찬 상태 1,153클럭

![log](docs/uvm_log.png)

### 커버리지 (20회 병합)

![coverage summary](docs/cov_summary.png)
![coverage hierarchy](docs/cov_hierarchy.png)
![covergroups](docs/cov_groups.png)

| 항목 | DUT (async_fifo) |
|---|---|
| Line | 100% |
| Condition | 100% |
| Branch | 100% |
| Toggle | 98.31% |
| Assertion | 100% |
| Covergroup 4개 | 100% |

- 테스트 하나만으로는 기능 커버리지가 다 채워지지 않습니다. basic은 full 관련 항목이 0%, full 테스트는 empty 진입이 빠집니다. 테스트 4개를 합쳐 100%가 되도록 시나리오를 나눴습니다.
- Toggle 미달 2비트: 포트 비트 1→0 중 `wrst_n`, `rrst_n`입니다. 시작할 때 리셋을 한 번 풀고 중간에 다시 걸지 않아서 생긴 것으로, 동작 중 리셋은 이번 검증 범위에서 제외했습니다.
- 전체 점수의 Assertion 75%는 UVM 라이브러리(uvm_pkg) 내부 assertion이 포함된 값이고, DUT의 SVA는 100%입니다.

![toggle](docs/cov_toggle.png)

### 버그 주입 (UVM 회귀)

위 버그 3개를 RTL에 하나씩 넣고 같은 회귀(20회)를 돌렸습니다.

| 버그 | 결과 | 검출 |
|---|---|---|
| full 비교 오류 | 0 / 20 PASS | 리셋 직후부터 wfull=1로 쓰기가 막혀 모든 테스트가 진행되지 못하고 타임아웃 |
| full 무시 | 10 / 20 PASS | full이 생기는 full·random 테스트 10회 모두 FAIL. full_test 기준 SVA `a_full_hold` 1건 → scoreboard 불일치 9건 → 포인터가 어긋나 진행이 멈추고 타임아웃. full이 생기지 않는 basic·empty는 PASS |
| 리셋 시 empty=0 | 0 / 20 PASS | mismatch 0 (데이터는 모두 일치), SVA `a_empty_after_reset`만 검출 (테스트마다 UVM_ERROR 1건) |

| full 비교 오류 | full 무시 | 리셋 시 empty=0 |
|---|---|---|
| ![bug1](docs/uvm_bug1.png) | ![bug2](docs/uvm_bug2.png) | ![bug3](docs/uvm_bug3.png) |

- 세 번째 버그는 scoreboard만으로는 통과했고 SVA로만 잡혔습니다. 위 테스트벤치와 같은 결론입니다.
- 두 번째 버그는 시나리오에 따라 검출 여부가 갈렸습니다. full 상태를 만드는 테스트를 따로 둔 이유입니다.

### 실행 방법 (VCS)

```
cd sim
make comp                              # 컴파일 (코드 커버리지 포함)
make run TEST=fifo_full_test SEED=3    # 테스트 1개
make regress                           # 테스트 4개 x seed 5개 + 결과 표
make cov                               # urg 리포트 → urg_report/dashboard.html
make comp DUMP=1; make run; make verdi # 파형 (fifo_uvm.fsdb)
```

## FPGA 구현

- Clocking Wizard(MMCM)로 100MHz에서 쓰기 50MHz, 읽기 37.5MHz 생성
- 두 클럭을 `set_clock_groups -asynchronous`로 비동기 처리
- 리셋은 MMCM locked와 버튼을 묶어 도메인별로 동기화(reset_sync)
- 두 클럭은 같은 100MHz에서 나온 클럭이라 완전히 독립된 비동기 클럭은 아닙니다. 타이밍 분석에서 비동기로 취급해 CDC 구조를 확인하는 용도입니다.

### 타이밍, 자원

![timing](docs/timing_summary.png)

| 자원 | 사용 |
|---|---|
| LUT | 50 |
| LUTRAM | 8 |
| FF | 125 |
| MMCM | 1 |

FF에는 보드 테스트용 회로(LFSR, 카운터)가 포함되어 있습니다.

### report_cdc

![report_cdc](docs/report_cdc.png)

빨간 박스는 포인터 동기화기, 노란 박스는 메모리 데이터 경로입니다.

- CDC-6 / CDC-3: Gray 포인터 경로가 ASYNC_REG 2단 동기화기(Depth 2)로 인식됨. CDC-6은 여러 비트가 함께 넘어간다는 경고이며, Gray 코드라 한 번에 1비트만 바뀌므로 문제없습니다.
- CDC-1 / CDC-15: 메모리에서 읽기 쪽 레지스터로 가는 데이터 경로입니다. 비동기 FIFO는 데이터를 동기화하지 않고, 해당 칸이 쓰인 뒤 포인터가 동기화되어 넘어온 다음에만 읽기 때문에 의도된 경로입니다.

### 보드 테스트

쓰기 쪽은 0부터 1씩 증가하는 값을 랜덤 간격으로 쓰고, 읽기 쪽은 랜덤 간격으로 읽으면서 순서가 맞는지 직접 검사합니다.

| LED | 의미 |
|---|---|
| LD0-LD7 | 읽은 개수 (상위 8비트, 약 1초마다 변화) |
| LD12 | MMCM locked |
| LD13 | wfull |
| LD14 | rempty |
| LD15 | 순서 오류 (꺼져 있어야 정상) |

![board](docs/board_photo.jpg)

동작 영상: [docs/board_demo.mp4](docs/board_demo.mp4)

## 파일 구성

```
rtl/
  async_fifo.sv    비동기 FIFO
  reset_sync.sv    리셋 동기화
  fifo_top.sv      Basys3 top (Clocking Wizard, 보드 테스트 회로)
tb/
  tb_async_fifo.sv 랜덤 테스트벤치 + SVA
  uvm/
    fifo_if.sv     인터페이스
    fifo_sva.sv    SVA 5개 (bind)
    fifo_pkg.sv    agent 2개, scoreboard, covergroup, env, test 4개
    tb_top.sv      클럭, 리셋, DUT, run_test
sim/
  Makefile         VCS 컴파일·실행·회귀·커버리지
  regress.py       테스트 x seed 회귀 결과 표
  cm_hier.cfg      코드 커버리지 대상 (DUT)
constrs/
  basys3_fifo.xdc
docs/
```

Clocking Wizard는 IP Catalog에서 `clk_wiz_0`(입력 100MHz, clk_out1 50MHz, clk_out2 37.5MHz, reset active high, locked)로 생성합니다.

## 한계

- 2단 동기화기를 1단으로 줄이는 오류는 RTL 시뮬레이션으로 검출되지 않습니다. 시뮬레이션에는 메타스테이빌리티가 없기 때문이며, 이 부분은 report_cdc로 확인했습니다.
- rdata는 메모리에서 바로 나가는 조합 출력입니다.
- 깊이는 2의 거듭제곱만 지원합니다.
