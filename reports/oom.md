# [Bug] OOM Crash - MEMORY_LIMIT=256MB에서 시작 약 32초 후 앱이 스스로 강제 종료됨

[README로 돌아가기](../README.md) · 다음: [CPU 과점유](cpu.md)

## 1. Description (현상 설명)

`agent-leak-app`을 `MEMORY_LIMIT=256`으로 실행하면 메모리 사용량이 계속 늘어나고, 약 32초 뒤 `SELF-TERMINATED (Memory Limit Exceeded)`를 출력하며 종료된다.

| 항목 | 내용 |
|---|---|
| 언제 | 2026-12-24 07:53:53 시작, 07:54:25 종료 (UTC) |
| 어디서 | Docker 컨테이너 (Ubuntu 22.04, aarch64, 컨테이너 메모리 제한 없음) |
| 무엇이 | `agent-leak-app-arm64` (PID 31) |
| 어떤 조건에서 | `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=10`, `MULTI_THREAD_ENABLE=false` |
| 어떻게 | 메모리가 약 3초마다 25MB씩 늘어 한도를 넘자 앱이 스스로 종료 |
| 왜 | 3장 참고 |

### 재현 방법

1. 컨테이너를 켠다.

   ```bash
   docker run -dit --rm --name b42 -v "$PWD":/work -e MEMORY_LIMIT=256 -e CPU_MAX_OCCUPY=10 -e MULTI_THREAD_ENABLE=false b42
   ```

2. 터미널 1에서 `script -f`로 출력을 저장하며 앱을 실행한다.
3. 터미널 2에서 `monitor.sh`를 실행해 메모리를 기록한다.
4. 약 32초 뒤 앱이 종료된다.

## 2. Evidence & Logs (증거 자료)

| 파일 | 내용 |
|---|---|
| [before.log](../evidence/oom/before.log) | `MEMORY_LIMIT=256` 앱 로그, 종료 코드 |
| [before-monitor.log](../evidence/oom/before-monitor.log) | `MEMORY_LIMIT=256` 관제 로그 |
| [after.log](../evidence/oom/after.log) | `MEMORY_LIMIT=300` 앱 로그 |
| [after-monitor.log](../evidence/oom/after-monitor.log) | `MEMORY_LIMIT=300` 관제 로그 |

### 관제 로그: 메모리가 줄지 않고 계속 상승

`monitor.sh`가 약 2초마다 잰 값이다. `USED`는 물리 메모리 사용량(RSS)이고 `MEM`은 `MEMORY_LIMIT`에 대한 비율이다.

```text
[2026-12-24 07:53:57] PROCESS: agent-leak-app (PID: 31) CPU: 0.0% | MEM: 15.2% USED: 38.9336 MB | DISK: 1%
[2026-12-24 07:54:06] PROCESS: agent-leak-app (PID: 31) CPU: 0.0% | MEM: 45.1% USED: 115.34 MB | DISK: 1%
[2026-12-24 07:54:14] PROCESS: agent-leak-app (PID: 31) CPU: 0.0% | MEM: 74.4% USED: 190.352 MB | DISK: 1%
[2026-12-24 07:54:25] PROCESS: agent-leak-app (PID: 31) CPU: 0.0% | MEM: 103.7% USED: 265.363 MB | DISK: 1%
[2026-12-24 07:54:26] PROCESS: agent-leak-app (PID: 31) has terminated.
```

같은 동안 CPU 사용률은 0~1%였다.

### 앱 로그: 종료 직전과 직후

```text
2026-12-24 07:54:19,685 [INFO] [MemoryWorker] Current Heap: 225MB
2026-12-24 07:54:22,716 [INFO] [MemoryWorker] Current Heap: 250MB
2026-12-24 07:54:25,742 [INFO] [MemoryWorker] Current Heap: 275MB
2026-12-24 07:54:25,742 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-12-24 07:54:25,743 [CRITICAL] [MemoryGuard] Self-terminating process 31 to prevent system instability.


>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<

Killed
```

`script`가 기록한 종료 코드는 `137`이다.

## 3. Root Cause Analysis (원인 분석)

### 확인된 사실

- **메모리가 일정한 속도로 늘었다.** 앱이 기록한 Heap은 평균 3.03초마다 25MB씩 늘었고, 종료될 때까지 한 번도 줄지 않았다.
- **앱이 스스로 종료했다.** 종료 코드 137은 128 + 9이므로 `SIGKILL`(9번 시그널)로 끝났다는 뜻이다. 커널의 OOM Killer도 `SIGKILL`을 쓰기 때문에 이 숫자만으로는 누가 종료했는지 구분할 수 없다. 앱의 `MemoryGuard`가 자기 PID인 31을 지목해 `Self-terminating process 31`을 남겼으므로 앱의 보호 정책에 의한 종료로 판단했다.
- **시스템 메모리가 바닥난 상황이 아니었다.** 전체 메모리는 약 12GB이고 앱은 약 265MB를 썼다. 여기서 말하는 OOM은 앱에 설정된 한도를 넘었다는 뜻이다.

### 추정

메모리를 해제하지 않고 쌓는 동작이 원인으로 보인다. 다음 두 가능성이 있다.

| 가능성 | 근거 |
|---|---|
| 메모리 누수 | `MEMORY_LIMIT=256`에서 종료될 때까지 메모리가 한 번도 줄지 않음 |
| 비우는 시점이 늦은 캐시 | `MEMORY_LIMIT=300`에서 앱이 스스로 메모리를 정리함 (`Memory Cache Flushed`) |

외부에서 잰 메모리와 로그만으로는 결함인지 의도된 설계인지 확정할 수 없다. 확정하려면 소스 코드나 힙 프로파일로 무엇이 쌓이는지, 그 데이터가 다시 쓰이는지 확인해야 한다.

### 관련 OS 동작 원리

- 프로세스가 메모리를 요청하고 실제로 쓰면 커널이 물리 메모리를 할당하고, 그만큼 RSS가 늘어난다. 프로세스가 돌려주지 않으면 종료될 때까지 계속 차지한다.
- 한 프로세스의 증가가 멈추지 않으면 다른 프로세스가 쓸 메모리가 줄어든다. 커널은 파일 캐시를 회수하고 스왑을 사용하며, 이 과정에서 시스템 전체가 느려진다. 그래도 부족하면 OOM Killer가 프로세스를 골라 종료한다.
- `MemoryGuard`는 그 단계에 이르기 전에 앱 하나만 종료해 시스템을 보호하는 장치로 볼 수 있다.
- `SIGKILL`은 프로세스가 받아서 처리할 수 없는 시그널이라, 종료 전 정리 작업을 할 기회가 없다.

### 앱 로그와 관제 값이 다른 이유

- **관제 값이 더 큰 구간**: 앱이 Heap을 75MB로 기록한 동안 RSS는 90.3MB였다. RSS에는 Heap에 쌓은 데이터뿐 아니라 프로그램 실행에 필요한 메모리도 포함된다. 데이터를 쌓기 전에 잰 RSS도 약 16.6MB였다(`after-monitor.log` 첫 줄).
- **마지막에 관제 값이 더 작은 이유**: 앱은 275MB를 기록하고 0.001초 뒤 종료를 시작했다. `monitor.sh`는 약 2초마다 재므로 마지막 증가분을 재지 못했고, 남은 값 265.4MB는 Heap이 250MB일 때의 RSS다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

`MEMORY_LIMIT`을 256에서 300으로 올렸다. 나머지 두 설정은 그대로 두었다.

### Before & After

| | Before | After |
|---|---|---|
| `MEMORY_LIMIT` | 256MB | 300MB |
| 앱의 설정 점검 | `WARNING: Recommend Over 256MB` | `OK` |
| 시작 ~ 끝 (UTC) | 07:53:53 ~ 07:54:25 | 07:58:31 ~ 07:59:54 |
| 실행 시간 | 약 32초 | 약 83초 (관찰을 마치고 직접 종료) |
| 메모리 증가 속도 | 약 3초마다 25MB | 약 3초마다 25MB |
| 관제한 최대 RSS | 265.4MB | 291.9MB |
| 한도에 도달했을 때 | `SELF-TERMINATED` | `MEMORY RECOVERED (Cache Cleared)` 후 계속 실행 |
| 종료 방식 | 앱이 스스로 종료 (137) | `Ctrl+C`로 직접 종료 |

After에서는 한도에 도달한 두 번 모두 메모리를 정리하고 계속 실행했다.

```text
2026-12-24 07:59:07,470 [INFO] [MemoryWorker] Current Heap: 300MB
2026-12-24 07:59:07,471 [WARNING] [MemoryWorker] Memory Usage Reached Limit (300MB). Starting cleanup...
2026-12-24 07:59:07,480 [INFO] [System] Memory Cache Flushed. Process Stabilized.
```

```text
[2026-12-24 07:59:06] PROCESS: agent-leak-app (PID: 25) CPU: 0.0% | MEM: 97.3% USED: 291.867 MB | DISK: 1%
[2026-12-24 07:59:08] PROCESS: agent-leak-app (PID: 25) CPU: 1.0% | MEM: 5.6% USED: 16.8242 MB | DISK: 1%
```

### 해석

- 한도가 커져서 늦게 종료된 것이 아니라 **한도에 도달했을 때의 동작이 달라졌다.** 256MB에서는 종료했고 300MB에서는 정리했다.
- 동작이 바뀌는 경계는 `Recommend Over 256MB` 문구로 볼 때 256MB로 추정한다. 직접 확인한 값은 256과 300뿐이다.
- 종료는 피했지만 정리한 뒤에도 메모리는 같은 속도로 다시 늘었다. 따라서 이 조치는 **증상을 피하는 임시 조치**이고 원인을 해결한 것은 아니다.

### 추가 제안

- 메모리에 쌓이는 데이터가 무엇인지 확인하고, 필요 없어진 데이터를 바로 해제한다.
- 캐시라면 최대 크기나 유효 시간을 정해, 한도에 도달하기 전에 오래된 항목부터 지운다.
- 한도가 256MB 이하일 때도 종료하기 전에 정리를 먼저 시도하게 한다.
- 256과 300 사이의 값(예: 257)으로 실행해 동작이 바뀌는 경계를 확인하고, 더 오래 관찰해 정리가 계속 반복되는지 확인한다.

## 5. 치명도, 알림, 예방

| 항목 | 내용 |
|---|---|
| 치명도 | **세 장애 중 1순위.** 서버의 메모리가 부족해지면 관계없는 프로세스까지 느려지거나 종료될 수 있다. 이번 실험에서는 `MemoryGuard`가 앱만 종료해 서버로 번지지 않았다. |
| 알림 조건 (제안) | 사용량이 `MEMORY_LIMIT`의 70%를 넘으면 경고. Before 기록에 적용하면 종료 약 11초 전인 07:54:14에 울린다. |
| 예방 우선순위 | 1순위. 쌓이는 데이터에 최대 크기와 유효 시간을 둔다. |
| 동시 장애 시 처리 | 공지와 증거 저장 뒤 가장 먼저 처리한다. 고갈되기 직전이면 증거 저장보다 먼저 한다. |

세 장애를 비교한 근거와 전체 절차는 [운영 개선안](operations.md)에 있다.

---

[README로 돌아가기](../README.md) · 다음: [CPU 과점유](cpu.md)
