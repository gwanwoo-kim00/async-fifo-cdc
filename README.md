# Asynchronous FIFO: CDC 설계, UVM 검증, FPGA 구현

- 서로 다른 클럭의 쓰기·읽기 도메인 사이에서 데이터를 넘기는 비동기 FIFO 설계 및 검증 (SystemVerilog)
- Gray 코드 포인터 + 2단 FF 동기화기로 CDC(Clock Domain Crossing) 처리
- 랜덤 테스트·SVA·UVM 검증 후 Basys3 보드 구현

## 선택 이유와 목표

**선택 이유**

- 클럭이 여러 개인 칩에서 데이터를 안전하게 넘기는 데 꼭 필요한 기본기
- 시뮬레이션만으로는 잡을 수 없는 CDC 문제를 직접 다뤄 보기 위함

**목표와 결과**

| 목표 | 결과 |
|---|---|
| 서로 다른 클럭 사이에서 데이터 손실·순서 오류 없이 전달 | 랜덤 1,000개 쓰기·읽기 errors 0, UVM 회귀 20 / 20 PASS |
| 테스트가 실제로 버그를 잡는지 확인 | 주입한 버그 3 / 3 검출 |
| 시뮬레이션으로 볼 수 없는 CDC 구조 확인 | report_cdc에서 2단 동기화기 인식 확인, 남은 경고의 원인 정리 |
| 실제 보드에서 동작 확인 | Basys3에서 50MHz / 37.5MHz로 동작, 순서 오류 LED 꺼짐 |

## 진행 내용 요약

| 단계 | 내용 | 결과 |
|---|---|---|
| RTL 설계 | Gray 포인터, 2단 동기화기, next 포인터 기반 full/empty | DEPTH 16, LUT 50 / LUTRAM 8 |
| SV 테스트벤치 | 기본 테스트(`tb_basic.sv`), 랜덤 테스트 + SVA 5개(`tb_async_fifo.sv`) | 기본 PASS, 랜덤 쓰기·읽기 1,000개 errors 0 |
| UVM 테스트벤치 | 도메인별 agent 2개, scoreboard, covergroup 4개, SVA bind | 테스트 4개 × seed 5개 = 20 / 20 PASS |
| 커버리지 | VCS + urg, 20회 병합 | Line·Cond·Branch·Assert·Covergroup 100%, Toggle 98.31% |
| 버그 주입 | RTL 버그 3개를 넣고 회귀 재실행 | 3개 모두 검출 (1개는 SVA로만 검출) |
| FPGA 구현 | Basys3, 50MHz / 37.5MHz 비동기 클럭, report_cdc | WNS 16.630ns (타이밍 충족), 보드 동작 중 순서 오류 LED 꺼짐 |

- 언어: SystemVerilog
- 역할: RTL 설계, 시뮬레이션·회귀 실행, 결과 분석, 보드 구현 (테스트벤치 코드는 AI 활용, 아래 개발 방식 참고)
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

파라미터: `DATA_WIDTH = 8`, `ADDR_WIDTH = 4` (DEPTH 16)

## 구조

![block diagram](docs/block_diagram.png)

- 쓰기 쪽: 다음 포인터 계산(binary +1, Gray 변환) → 포인터 레지스터(wbin, wptr) → full 판단
- 읽기 쪽: 같은 구조로 rbin, rptr → empty 판단
- 동기화기: 상대 도메인의 Gray 포인터를 자기 클럭으로 2단 FF를 거쳐 받음 (rptr → wq1_rptr → wq2_rptr, wptr → rq1_wptr → rq2_wptr)
- 메모리: 16 x 8bit, 쓰기 클럭으로 쓰고 읽기 주소로 바로 출력. 리셋을 넣지 않아 LUT RAM(RAM32M)으로 합성됨

Vivado RTL 회로도

![RTL schematic](docs/rtl_schematic.png)

## 동작 원리

**포인터 폭**

- 주소 4비트, 포인터 5비트 (`PTR_WIDTH = ADDR_WIDTH + 1`)
- 맨 위 비트 = 몇 바퀴째인지 표시
- 아래 4비트가 같을 때: 맨 위 비트도 같으면 empty, 맨 위 비트만 다르면 full

**Gray 코드**

- 다른 도메인으로 넘기는 포인터는 Gray 코드(`(bin >> 1) ^ bin`)로 변환
- 값이 1 증가할 때 1비트만 변화 → 바뀌는 순간에 읽혀도 이전 값 또는 새 값 중 하나
- binary는 7 → 8처럼 여러 비트가 동시에 바뀌어 엉뚱한 값으로 읽힐 위험

**2단 동기화기**

- 첫 번째 FF가 메타스테이블이 되어도 한 클럭 동안 안정 시간 확보 후 두 번째 FF에서 수신
- 동기화기 레지스터에 `ASYNC_REG` 속성 적용

**full / empty**

- 다음 포인터 값(next)으로 비교해 레지스터에 저장 → 포인터가 바뀌는 엣지에서 플래그도 함께 변화

```systemverilog
rempty <= (rgraynext == rq2_wptr);
wfull  <= (wgraynext == {~wq2_rptr[PTR_WIDTH-1:PTR_WIDTH-2], wq2_rptr[PTR_WIDTH-3:0]});
```

- full: Gray 코드에서 "한 바퀴 차이" = 위 2비트 반전인 점 이용
- 예: 읽기 0(Gray 00000), 쓰기 16(Gray 11000) → 읽기 포인터 위 2비트 반전값과 일치 → full
- 동기화된 상대 포인터는 2클럭 늦은 값 → 플래그가 늦게 풀릴 수는 있음
- 늦게 풀리는 쪽으로만 틀리므로 overflow·underflow 없음

![CDC sync](docs/wave_cdc_sync.png)

- wptr 00000 → 00001 → 00011 → 00010, 1비트씩 변화
- 읽기 클럭으로 rq1_wptr → rq2_wptr 순서로 전달된 뒤 rempty 하강

## 검증

### 테스트벤치 구성

- `tb_basic.sv`: 리셋, 3개 쓰고 읽기, 16개 채우기, full에서 쓰기 시도, 다 비우기를 순서대로 확인
- `tb_async_fifo.sv`: 아래 구성의 랜덤 테스트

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
| 가득 채우기 | 16개 쓴 뒤 full 확인, full 상태에서 쓰기 시도 | full=1 유지, 저장된 16개 값 그대로, PASS |
| 다 비우기 | 16개를 순서대로 읽은 뒤 empty 확인 | PASS |
| 랜덤 1구간 | 쓰기 80%, 읽기 40% (주로 가득 찬 상태) | 아래 |
| 랜덤 2구간 | 쓰기 30%, 읽기 90% (주로 빈 상태) | 아래 |

```
writes=1000 reads=1000 errors=0
full cycles=1160 empty cycles=638
TEST PASSED
```

- 가득 찬 상태 1,160클럭, 빈 상태 638클럭 → 두 경계 조건 모두 충분히 발생

![full block](docs/wave_full_block.png)

- 16번째 쓰기에서 wfull=1
- 이후 winc=1, wdata=ff 인가에도 wbin 16 유지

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

RTL에 버그를 하나씩 넣어 테스트벤치 검출 여부 확인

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

- 세 번째 버그: 데이터 불일치 0건 → 스코어보드만으로는 통과, SVA로만 검출
- 첫 번째 버그는 두 포인터가 같을 때를 full로 판단하는 오류이며, 리셋 해제 후 첫 쓰기 시점에 따라 증상이 다름
  - 첫 클럭에 바로 쓰기(이 테스트벤치): 포인터가 달라져 full이 뜨지 않고, 16개를 넘겨 써서 덮어쓰기 발생 → 데이터 불일치
  - 한 클럭 이상 쉬고 쓰기(아래 UVM 회귀): 0 == 0으로 full이 되어 쓰기가 계속 막힘 → 타임아웃

![bug full ignored](docs/wave_bug_full_ignored.png)

- full 무시 버그: wfull=1인데 wbin 계속 증가, 테스트벤치 카운트(n_write)와 어긋남

## UVM 테스트벤치

같은 DUT를 UVM 환경으로 재검증, 코드·기능 커버리지 측정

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

- 클럭 도메인별 agent 분리 → 쓰기·읽기가 각자 클럭에서 독립적으로 요청
- sequence rate: 매 클럭 요청 확률(%), 기존 테스트벤치의 쓰기·읽기 확률과 같은 의미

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

- 테스트 1개로는 기능 커버리지 미달 (basic: full 항목 0%, full 테스트: empty 진입 누락) → 테스트 4개 병합 시 100%
- Toggle 미달 2비트: `wrst_n`, `rrst_n`의 1→0 (시작 시 리셋 해제 후 재인가 없음, 동작 중 리셋은 검증 범위 제외)
- 전체 Assertion 75%: UVM 라이브러리(uvm_pkg) 내부 assertion 포함 값, DUT SVA는 100%

![toggle](docs/cov_toggle.png)

### 버그 주입 (UVM 회귀)

기존 버그 3개를 RTL에 하나씩 넣고 같은 회귀(20회) 실행

| 버그 | 결과 | 검출 |
|---|---|---|
| full 비교 오류 | 0 / 20 PASS | 리셋 직후부터 wfull=1로 쓰기가 막혀 모든 테스트가 진행되지 못하고 타임아웃 |
| full 무시 | 10 / 20 PASS | full이 생기는 full·random 테스트 10회 모두 FAIL. full_test 기준 SVA `a_full_hold` 1건 → scoreboard 불일치 9건 → 포인터가 어긋나 진행이 멈추고 타임아웃. full이 생기지 않는 basic·empty는 PASS |
| 리셋 시 empty=0 | 0 / 20 PASS | mismatch 0 (데이터는 모두 일치), SVA `a_empty_after_reset`만 검출 (테스트마다 UVM_ERROR 1건) |

| full 비교 오류 | full 무시 | 리셋 시 empty=0 |
|---|---|---|
| ![bug1](docs/uvm_bug1.png) | ![bug2](docs/uvm_bug2.png) | ![bug3](docs/uvm_bug3.png) |

- 리셋 시 empty=0: scoreboard로는 통과, SVA로만 검출 (기존 테스트벤치와 같은 결론)
- full 무시: 시나리오에 따라 검출 여부가 갈림 → full 상태를 만드는 테스트를 별도로 둔 이유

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
- 두 클럭 모두 같은 100MHz에서 생성 → 완전히 독립된 비동기 클럭은 아님
- 타이밍 분석에서 비동기로 취급해 CDC 구조를 확인하는 용도

### 타이밍, 자원

![timing](docs/timing_summary.png)

| 자원 | 사용 |
|---|---|
| LUT | 50 |
| LUTRAM | 8 |
| FF | 125 |
| MMCM | 1 |

- FF 수에 보드 테스트용 회로(LFSR, 카운터) 포함

### report_cdc

![report_cdc](docs/report_cdc.png)

- 빨간 박스: 포인터 동기화기, 노란 박스: 메모리 데이터 경로

- CDC-6 / CDC-3: Gray 포인터 경로가 ASYNC_REG 2단 동기화기(Depth 2)로 인식됨
  - CDC-6은 여러 비트가 함께 넘어간다는 경고, Gray 코드라 한 번에 1비트만 바뀌므로 문제없음
- CDC-1 / CDC-15: 메모리 → 읽기 쪽 레지스터 데이터 경로
  - 데이터는 동기화하지 않고, 해당 칸이 쓰인 뒤 포인터가 동기화되어 넘어온 다음에만 읽으므로 의도된 경로

### 보드 테스트

- 쓰기 쪽: 0부터 1씩 증가하는 값을 랜덤 간격으로 쓰기
- 읽기 쪽: 랜덤 간격으로 읽으며 순서 직접 검사

| LED | 의미 |
|---|---|
| LD0-LD7 | 읽은 개수 (상위 8비트, 약 1초마다 변화) |
| LD12 | MMCM locked |
| LD13 | wfull |
| LD14 | rempty |
| LD15 | 순서 오류 (꺼져 있어야 정상) |

![board](docs/board_photo.jpg)

동작 영상: [docs/board_demo.mp4](docs/board_demo.mp4)

## 트러블슈팅

### 1. `create_clock` 중복으로 Critical Warning 발생

- 현상: 구현 단계에서 Critical Warning (Constraints 18-1055, 18-1056)
- 원인: XDC에 100MHz 입력 클럭을 `create_clock`으로 정의했는데, Clocking Wizard IP도 같은 입력 클럭을 이미 정의
- 해결: XDC의 `create_clock`을 지우고 합성부터 다시 실행
- 결과: 경고 사라짐, WNS 16.630ns로 타이밍 충족

### 2. report_cdc의 CDC-1 Critical

- 현상: 포인터를 2단으로 동기화했는데도 CDC-1(Critical) 표시
- 원인: 포인터가 아니라 메모리에서 읽기 쪽 레지스터로 가는 데이터 경로. 데이터에는 동기화기가 없음
- 판단: 쓰기가 끝난 뒤 넘어온 포인터를 보고 읽으므로, 읽는 시점에 데이터는 이미 고정된 상태. 수정하지 않고 의도된 경로로 정리
- 확인: 포인터 경로는 ASYNC_REG 2단 동기화기(Depth 2)로 인식됨

## 인사이트

- 데이터가 모두 맞아도 버그는 남을 수 있음. 리셋 값 버그는 스코어보드를 통과했고 SVA로만 검출
- 테스트가 그 상황을 만들지 않으면 버그도 보이지 않음. full 무시 버그는 full이 생기는 테스트에서만 검출
- 같은 버그도 자극 시점에 따라 증상이 다름. 증상보다 원인이 되는 조건을 찾아야 함
- 도구마다 잡는 문제가 다름. 기능은 시뮬레이션, CDC 구조는 report_cdc, 타이밍은 STA로 확인

## 개발 방식 (AI 활용)

| 영역 | AI | 직접 작성 · 수행 |
|---|---|---|
| FIFO RTL (`async_fifo.sv`) | 힌트, 리뷰 | 설계, 코드 작성 |
| 리셋 동기화, 보드 top, XDC | 코드 작성 | Vivado 합성·구현, 경고 해결, 보드 동작 확인 |
| 기본·랜덤 테스트벤치, SVA | 코드 작성 | 시뮬레이션, 파형 분석, 버그 주입 |
| UVM 테스트벤치, 회귀 스크립트 | 코드 작성 | VCS 회귀 실행, 커버리지·버그 주입 결과 분석 |

- AI 결과물 확인 방법: 버그 3개를 주입해 테스트벤치가 실제로 검출하는지 확인, 커버리지로 빠진 상황 확인

## 파일 구성

```
rtl/
  async_fifo.sv    비동기 FIFO
  reset_sync.sv    리셋 동기화
  fifo_top.sv      Basys3 top (Clocking Wizard, 보드 테스트 회로)
tb/
  tb_basic.sv      기본 테스트벤치 (리셋, 순서, full, empty)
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

- Clocking Wizard: IP Catalog에서 `clk_wiz_0`로 생성 (입력 100MHz, clk_out1 50MHz, clk_out2 37.5MHz, reset active high, locked)

## 한계

- 2단 동기화기를 1단으로 줄이는 오류는 RTL 시뮬레이션으로 검출 불가 (시뮬레이션에 메타스테이빌리티 없음) → report_cdc로 확인
- rdata: 메모리에서 바로 나가는 조합 출력
- DEPTH: 2의 거듭제곱만 지원
