# [Bug] 교착상태 - MULTI_THREAD_ENABLE=true에서 두 스레드가 서로의 락을 기다리며 앱이 멈춤

이전: [CPU 과점유](cpu.md) · [README로 돌아가기](../README.md) · 다음: [스케줄링 추론](scheduling.md)

## 1. Description (현상 설명)

`agent-leak-app`을 `MULTI_THREAD_ENABLE=true`로 실행하면 약 9초 뒤 `WAITING ... (Status: BLOCKED)` 로그를 남기고 더 진행하지 않는다. 앱은 종료되지 않고 프로세스가 그대로 남아 있다.

| 항목 | 내용 |
|---|---|
| 언제 | 2026-12-25 01:04:30 첫 로그, 01:04:39 마지막 로그 (UTC) |
| 어디서 | Docker 컨테이너 (Ubuntu 22.04, aarch64, 코어 15개) |
| 무엇이 | `agent-leak-app-arm64` (PID 1028) |
| 어떤 조건에서 | `MULTI_THREAD_ENABLE=true`, `MEMORY_LIMIT=300`, `CPU_MAX_OCCUPY=50` |
| 어떻게 | 두 스레드가 락을 하나씩 쥔 채 상대가 쥔 락을 기다림 |
| 왜 | 3장 참고 |

### 재현 방법

1. 컨테이너를 켠다.

   ```bash
   docker run -dit --rm --name b42 -v "$PWD":/work -e MEMORY_LIMIT=300 -e CPU_MAX_OCCUPY=50 -e MULTI_THREAD_ENABLE=true b42
   ```

2. 터미널 1에서 `script -f`로 출력을 저장하며 앱을 실행한다.
3. 터미널 2에서 `monitor.sh`를 실행한다.
4. `BLOCKED` 로그가 나온 뒤 앱을 끄지 않은 채로 `ps -ef`, `ps -L`, 로그 파일 크기를 간격을 두고 두 번 기록한다.

## 2. Evidence & Logs (증거 자료)

| 파일 | 내용 |
|---|---|
| [before.log](../evidence/deadlock/before.log) | `MULTI_THREAD_ENABLE=true` 앱 로그, 종료 코드 |
| [before-monitor.log](../evidence/deadlock/before-monitor.log) | `MULTI_THREAD_ENABLE=true` 관제 로그 |
| [before-state.log](../evidence/deadlock/before-state.log) | 멈춘 동안의 프로세스, 스레드, 로그 크기 (2회) |
| [before-stack.log](../evidence/deadlock/before-stack.log) | 멈춘 스레드의 커널 스택과 시스템 콜 (2회, 별도 실행) |
| [before-stack-app.log](../evidence/deadlock/before-stack-app.log) | 스택을 기록한 실행의 앱 로그 |
| [after.log](../evidence/deadlock/after.log) | `MULTI_THREAD_ENABLE=false` 앱 로그 |
| [after-monitor.log](../evidence/deadlock/after-monitor.log) | `MULTI_THREAD_ENABLE=false` 관제 로그 |

### 앱 로그: 락을 얻은 뒤 멈춘 지점

락을 얻고 기다린 줄만 뽑은 것이다. 마지막 줄이 앱이 남긴 마지막 로그다.

```text
2026-12-25 01:04:37,155 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-12-25 01:04:37,156 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-12-25 01:04:39,164 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
2026-12-25 01:04:39,165 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
2026-12-25 01:04:39,168 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
2026-12-25 01:04:39,168 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

### 프로세스 상태: 살아 있지만 진행이 없음

마지막 로그로부터 약 16초 뒤의 기록이다.

```text
2026-12-25 01:04:55
agent_u+    1027    1026  0 01:04 pts/1    00:00:00 /opt/agent/agent-leak-app-arm64
agent_u+    1028    1027  0 01:04 pts/1    00:00:00 /opt/agent/agent-leak-app-arm64
    PID     TID STAT     TIME COMMAND
   1028    1028 SNl+ 00:00:00 agent-leak-app-
   1028    1091 SNl+ 00:00:00 agent-leak-app-
   1028    1092 SNl+ 00:00:00 agent-leak-app-
2836 /work/evidence/deadlock/before.log
```

21초 뒤인 01:05:16에 다시 기록한 결과도 시각을 뺀 모든 값이 같았다.

| 확인한 것 | 01:04:55 | 01:05:16 | 뜻 |
|---|---|---|---|
| PID 1028 | 있음 | 있음 | 프로세스가 살아 있음 |
| 스레드 3개의 `STAT` | 모두 `S` | 모두 `S` | 실행하지 않고 대기 중 |
| 스레드 3개의 누적 CPU 시간 | `00:00:00` | `00:00:00` | 초 단위로는 CPU 사용이 늘지 않음 |
| 로그 파일 크기 | 2836바이트 | 2836바이트 | 새 로그가 없음 |

### 스택: 멈춘 지점

같은 설정으로 다시 실행해 멈춘 상태를 만든 뒤, 커널이 보여 주는 `/proc/<PID>/task/<TID>/`의 `stack`, `wchan`, `syscall`을 읽었다. 이 실행의 마지막 로그는 13:59:19.616이고, 약 28초 뒤와 48초 뒤에 두 번 기록했다. 아래는 스레드 하나의 기록이다.

```text
2026-12-25 13:59:47
TID 14 wchan=futex_wait syscall=98 0x3d559de0 0x189 0x0 0x0 0x0 0xffffffff 0xffff935edb70 0xffff947ccb8c
[<0>] futex_wait+0x1a4/0x370
[<0>] __arm64_sys_futex+0x11c/0x320
[<0>] do_el0_svc+0x70/0xe8
[<0>] el0_svc+0x28/0x78
[<0>] el0t_64_sync_handler+0x40/0x100
[<0>] el0t_64_sync+0x154/0x158
```

| TID | 멈춘 함수 | 기다리는 주소 | 제한 시간 | 14:00:07에 다시 기록한 결과 |
|---|---|---|---|---|
| 13 (메인 스레드) | `futex_wait` | `0xffff8c000b70` | `0x0` (없음) | 같음 |
| 14 | `futex_wait` | `0x3d559de0` | `0x0` (없음) | 같음 |
| 15 | `futex_wait` | `0x3d562bb0` | `0x0` (없음) | 같음 |

`syscall`의 98은 arm64의 `futex` 시스템 콜 번호이고, 이어지는 값 중 첫 번째가 기다리는 주소, 네 번째가 제한 시간이다. 스택은 아래에서 위로 호출된 순서이며, 맨 위의 `futex_wait`가 멈춘 지점이다.

기록에 쓴 명령은 다음과 같다. 스택은 관리자 권한이 있어야 읽을 수 있다.

```bash
docker exec --privileged -u root b42 bash -c 'P=$(pgrep -n agent-leak-app); for n in 1 2; do date "+%F %T"; for t in /proc/$P/task/*; do echo "TID ${t##*/} wchan=$(cat $t/wchan) syscall=$(cat $t/syscall)"; cat $t/stack; done; echo; [ $n = 1 ] && sleep 20; done'
```

### 관제 로그: CPU를 쓰지 않음

아래는 멈춘 뒤의 기록에서 뽑은 것이다. 마지막 줄은 직접 `kill`로 종료한 뒤의 기록이다.

```text
[2026-12-25 01:04:43] PROCESS: agent-leak-app (PID: 1028) CPU: 0.0% | MEM: 4.6% USED: 13.8047 MB | DISK: 1%
[2026-12-25 01:05:28] PROCESS: agent-leak-app (PID: 1028) CPU: 0.0% | MEM: 3.3% USED: 9.94531 MB | DISK: 1%
[2026-12-25 01:05:30] PROCESS: agent-leak-app (PID: 1028) CPU: 0.0% | MEM: 3.3% USED: 9.94531 MB | DISK: 1%
[2026-12-25 01:05:32] PROCESS: agent-leak-app (PID: 1028) has terminated.
```

CPU는 측정한 50줄 모두 `0.0%`다. 메모리는 16.7MB에서 9.9MB로 줄었고 늘어난 것은 01:04:37에 0.1MB뿐이다. 줄어든 이유는 이 기록만으로는 알 수 없다.

## 3. Root Cause Analysis (원인 분석)

### 확인된 사실

- **프로세스는 끝나지 않았다.** 마지막 로그 이후 약 51초가 지난 01:05:30에도 PID 1028이 있었다.
- **진행이 없었다.** 그동안 새 로그가 없었고 CPU 사용률은 0.0%였다.
- **두 스레드가 서로 상대가 쥔 락을 요청했다.** 로그를 스레드별로 나누면 다음과 같다.

| 스레드 | 쥔 자원 | 얻은 시각 | 기다리는 자원 | 기다리기 시작한 시각 |
|---|---|---|---|---|
| Worker-Thread-1 | `Shared_Memory_A` | 01:04:37.155 | `Socket_Pool_B` | 01:04:39.165 |
| Worker-Thread-2 | `Socket_Pool_B` | 01:04:37.156 | `Shared_Memory_A` | 01:04:39.168 |

- **스레드 3개가 모두 락을 기다리는 함수에서 멈췄다.** 별도 실행에서 읽은 스택의 맨 위가 모두 `futex_wait`였고, 20초 뒤에도 같은 주소를 기다리고 있었다. `futex`(fast userspace mutex)는 리눅스에서 락을 기다릴 때 쓰는 시스템 콜이다.
- **제한 시간 없이 기다렸다.** 세 스레드 모두 `futex`의 제한 시간이 `0x0`이므로 시간이 지나도 저절로 깨어나지 않는다.

### 추론: 교착상태

스레드 1은 B를 얻어야 작업을 끝내고 A를 놓을 수 있는데, B는 스레드 2가 쥐고 있다. 스레드 2는 A를 얻어야 작업을 끝내고 B를 놓을 수 있는데, A는 스레드 1이 쥐고 있다. 둘 다 기다리는 동안 쥔 락을 놓지 않으므로 이 대기는 스스로 끝나지 않는다.

스택은 이 추론을 보강한다. 작업 스레드로 보이는 14번과 15번은 서로 다른 주소를 기다리므로 같은 락 하나에 몰린 것이 아니다. 13번은 PID와 같은 메인 스레드이며, `Waiting for worker threads to complete transactions...` 로그로 볼 때 두 스레드가 끝나기를 기다리는 것으로 추정한다.

자원 할당 그래프로 그리면 화살표가 출발한 곳으로 돌아온다. `자원 → 스레드`는 쥐고 있다는 뜻이고, `스레드 → 자원`은 기다린다는 뜻이다.

```mermaid
graph LR
    A["Shared_Memory_A"] -->|쥐고 있음| T1(["Worker-Thread-1"])
    T1 -->|기다림| B["Socket_Pool_B"]
    B -->|쥐고 있음| T2(["Worker-Thread-2"])
    T2 -->|기다림| A
```

교착상태의 네 조건과 근거는 다음과 같다.

| 조건 | 근거 | 구분 |
|---|---|---|
| 상호 배제 | 한 스레드가 쥔 락을 다른 스레드가 요청하자 `BLOCKED`가 됨 | 로그로 확인 |
| 점유 대기 | 두 스레드 모두 `LOCK ACQUIRED ... (Holding...)` 뒤에 락을 놓았다는 로그 없이 `WAITING`을 남김 | 로그로 확인 |
| 비선점 | 약 51초 동안 락이 회수되거나 대기가 풀린 기록이 없고, 제한 시간 없이 기다림 | 추정 |
| 순환 대기 | 스레드 1 → B → 스레드 2 → A → 스레드 1 | 로그로 확인 |

### 다른 "멈춤"과 구분한 근거

| 다른 가능성 | 아니라고 본 이유 |
|---|---|
| 프로세스 종료 | PID가 남아 있음 |
| 무한 루프 | CPU가 0.0%이고 스레드가 `R`이 아니라 `S` 상태 |
| 할 일이 없는 정상 대기 | 마지막 로그가 작업 완료가 아니라 `Need resource ... to finish job`과 `BLOCKED`임. 끝내지 못한 작업이 있음 |
| 평범한 락 경합 | 락을 쥔 쪽도 상대를 기다리므로 락이 풀릴 수 없음 |

CPU 0.0%와 `S` 상태는 정상 대기에서도 똑같이 나온다. 따라서 교착상태로 판단한 결정적인 근거는 자원 사용량이 아니라 **스레드별 락 로그**다.

### 관련 OS 동작 원리

- 락은 여러 스레드가 같은 데이터를 동시에 바꿔 값이 잘못되는 것을 막으려고, 한 번에 한 스레드만 쓰게 하는 장치다.
- 다른 스레드가 쥔 락을 요청하면 보통 커널이 요청한 스레드를 재운다. 잠든 스레드는 CPU를 받지 않으며 락이 풀려야 깨어난다. 그래서 교착상태에서는 CPU 사용률이 0%에 가깝다.
- 커널은 보통 이런 대기를 오류로 보지 않아서 프로세스를 종료하지 않는다. OOM(137)이나 CPU 과점유(143)와 달리 앱이 스스로 끝나지 않았고, 이번 143은 직접 보낸 `kill`의 결과다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

1. 멈춘 앱은 증거를 저장한 뒤 `kill`로 종료했다. `SIGTERM`으로 종료됐다(143).
2. `MULTI_THREAD_ENABLE`을 `true`에서 `false`로 바꿔 다시 실행했다. 나머지 두 설정은 그대로 두었다.

### Before & After

| | Before | After |
|---|---|---|
| `MULTI_THREAD_ENABLE` | `true` | `false` |
| 앱의 설정 점검 | `WARNING`, `POTENTIAL DEADLOCK IN CONCURRENT MODE` | `OK` |
| 첫 로그 ~ 마지막 로그 (UTC) | 01:04:30 ~ 01:04:39 | 01:07:54 ~ 01:08:41 |
| 로그가 계속 나왔나 | 약 9초 만에 멈춤 | 직접 종료할 때까지 약 47초 동안 계속 나옴 (가장 긴 간격 약 3.1초) |
| `Worker-Thread` 로그 | 10줄 | 0줄 |
| `BLOCKED` 로그 | 2줄 | 0줄 |
| 관제한 CPU | 50줄 모두 0.0% | 39줄 중 18줄에서 사용, 최대 50.0% |
| 관제한 메모리 | 9.9~16.7MB | 15.5~290.4MB |
| 종료 방식 | 멈춘 앱을 `kill`로 종료 (143) | `Ctrl+C`로 직접 종료 |

After에서는 작업이 끝까지 진행됐고 그 뒤에도 앱이 계속 일했다.

```text
2026-12-25 01:07:57,116 [INFO] [Scheduler] All tasks completed.
2026-12-25 01:07:57,127 [INFO] [MemoryWorker] Current Heap: 25MB
2026-12-25 01:07:57,128 [INFO] [CpuWorker] Current Load: 5.00%
2026-12-25 01:08:41,533 [INFO] [MemoryWorker] Current Heap: 75MB
```

`after.log` 끝의 `KeyboardInterrupt`와 `Traceback`은 `Ctrl+C`로 종료할 때 나온 것이며 장애가 아니다.

### 해석

- After에는 두 락을 얻으려던 Worker-Thread-1과 2가 실행된 기록이 없다. 락을 두고 경쟁하는 스레드가 없으므로 순환 대기도 생기지 않았다.
- 앱 전체가 한 작업씩 실행된 것은 아니다. Thread-A, B, C는 차례로 끝났지만 `MemoryWorker`와 `CpuWorker`는 같은 시각에 시작해 번갈아 로그를 남겼다.
- 따라서 이 조치는 동시 처리를 포기해 교착상태를 피한 **완화 조치**다. 락을 얻는 순서를 고친 것이 아니므로 `true`로 되돌리면 다시 생길 수 있다.

### 이 비교의 한계

- After는 같은 작업을 교착상태 없이 끝냈다는 증거가 아니다. Before의 두 스레드가 하던 작업(`Processing critical data in Memory A`, `Establishing network connections in Pool B`)이 After 로그에는 없다.
- 각 설정의 기록은 한 번씩이고, After는 약 47초만 관찰했다.
- 스택은 커널 쪽의 멈춘 지점이다. 어떤 주소가 `Shared_Memory_A`인지, 어떤 TID가 Worker-Thread-1인지는 나오지 않는다. 그래서 누가 무엇을 쥐었는지는 앱의 락 로그로 판단했다.
- `futex_wait`는 정상적으로 기다리는 스레드에서도 나올 수 있어 스택만으로 교착상태라고 할 수 없다.

### 근본 해결 제안

앱 코드를 고쳐야 하는 방법이며 이번 실험에서 검증하지 않았다.

1. **락을 얻는 순서를 통일한다 (우선).** 모든 스레드가 `Shared_Memory_A` → `Socket_Pool_B` 순서로 얻게 한다. 스레드 2가 B를 쥐지 않은 채 A를 기다리므로 스레드 1이 B까지 얻어 작업을 끝낼 수 있다. 순환 대기 조건을 깬다.
2. **타임아웃과 재시도를 넣는다 (보완).** 일정 시간 안에 락을 얻지 못하면 쥔 락을 놓고 다시 시도한다. 둘이 동시에 놓고 다시 시도하기를 반복하는 라이브락을 막으려면 재시도 간격을 무작위로 두고, 락을 놓기 전에 하던 작업을 되돌려야 한다.
3. **진행이 없는 상태를 감지한다.** 교착상태에서는 프로세스가 살아 있어 PID 확인만으로는 장애를 알 수 없다. 마지막 로그 이후 지난 시간도 함께 감시한다.

## 5. 치명도, 알림, 예방

| 항목 | 내용 |
|---|---|
| 치명도 | **세 장애 중 2순위.** 결제 같은 핵심 기능이 멈출 수 있고 스스로 회복하지 않는다. 프로세스가 살아 있어 발견도 늦어진다. |
| 알림 조건 (제안) | PID는 있는데 15초 넘게 새 로그가 없으면 경고. Before 기록에 적용하면 01:04:54에 울린다. |
| 예방 우선순위 | 2순위. 락을 얻는 순서를 통일하고 타임아웃과 재시도를 추가한다. |
| 동시 장애 시 처리 | 메모리 다음에 처리한다. 재시작하면 스레드 상태와 스택이 사라지므로 먼저 저장한다. |

세 장애를 비교한 근거와 전체 절차는 [운영 개선안](operations.md)에 있다.

---

이전: [CPU 과점유](cpu.md) · [README로 돌아가기](../README.md) · 다음: [스케줄링 추론](scheduling.md)
