# [Bug] CPU 과점유 - CPU_MAX_OCCUPY=60에서 부하 상승 약 31초 후 워치독이 앱을 종료함

## 1. Description (현상 설명)

`agent-leak-app`을 `CPU_MAX_OCCUPY=60`으로 실행하면 앱의 CPU 부하가 5%에서 계속 올라가고, 약 31초 뒤 53.97%에서 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`을 출력하며 종료된다.

| 항목 | 내용 |
|---|---|
| 언제 | 2026-12-24 14:38:58 CPU 작업 시작, 14:39:29 종료 (UTC) |
| 어디서 | Docker 컨테이너 (Ubuntu 22.04, aarch64, 코어 15개) |
| 무엇이 | `agent-leak-app-arm64` (PID 673) |
| 어떤 조건에서 | `CPU_MAX_OCCUPY=60`, `MEMORY_LIMIT=300`, `MULTI_THREAD_ENABLE=false` |
| 어떻게 | CPU 부하가 앱의 기준을 넘자 워치독이 `SIGTERM`으로 종료 |
| 왜 | 3장 참고 |

### 재현 방법

1. 컨테이너를 켠다.

   ```bash
   docker run -dit --rm --name b42 -v "$PWD":/work -e MEMORY_LIMIT=300 -e CPU_MAX_OCCUPY=60 -e MULTI_THREAD_ENABLE=false b42
   ```

2. 터미널 1에서 `script -f`로 출력을 저장하며 앱을 실행한다.
3. 터미널 2에서 `monitor.sh`를 실행해 CPU를 기록한다.
4. 부하가 50%를 넘은 직후 앱이 종료된다. 부하가 오르는 폭이 일정하지 않아 종료까지 걸리는 시간은 실행마다 다르다.

## 2. Evidence & Logs (증거 자료)

| 파일 | 내용 |
|---|---|
| [before.log](../evidence/cpu/before.log) | `CPU_MAX_OCCUPY=60` 앱 로그, 종료 코드 |
| [before-monitor.log](../evidence/cpu/before-monitor.log) | `CPU_MAX_OCCUPY=60` 관제 로그 |
| [after.log](../evidence/cpu/after.log) | `CPU_MAX_OCCUPY=50` 앱 로그, 종료 코드 |
| [after-monitor.log](../evidence/cpu/after-monitor.log) | `CPU_MAX_OCCUPY=50` 관제 로그 |

### 관제 로그: 앱의 CPU 사용률이 상승

`monitor.sh`가 `top`으로 이 앱의 프로세스만 잰 값이다. 한 줄의 `CPU`는 1초 평균이 아니라 **0.1초씩 10번 잰 값 중 가장 큰 값**이다. 아래는 0%보다 큰 줄을 모두 뽑은 것이고, 마지막 줄은 종료 기록이다.

```text
[2026-12-24 14:39:01] PROCESS: agent-leak-app (PID: 673) CPU: 10.0% | MEM: 5.6% USED: 16.6602 MB | DISK: 1%
[2026-12-24 14:39:05] PROCESS: agent-leak-app (PID: 673) CPU: 9.1% | MEM: 5.1% USED: 15.207 MB | DISK: 1%
[2026-12-24 14:39:11] PROCESS: agent-leak-app (PID: 673) CPU: 10.0% | MEM: 5.1% USED: 15.207 MB | DISK: 1%
[2026-12-24 14:39:15] PROCESS: agent-leak-app (PID: 673) CPU: 27.3% | MEM: 5.1% USED: 15.207 MB | DISK: 1%
[2026-12-24 14:39:17] PROCESS: agent-leak-app (PID: 673) CPU: 30.0% | MEM: 5.1% USED: 15.207 MB | DISK: 1%
[2026-12-24 14:39:21] PROCESS: agent-leak-app (PID: 673) CPU: 27.3% | MEM: 5.1% USED: 15.207 MB | DISK: 1%
[2026-12-24 14:39:27] PROCESS: agent-leak-app (PID: 673) CPU: 40.0% | MEM: 5.1% USED: 15.2109 MB | DISK: 1%
[2026-12-24 14:39:30] PROCESS: agent-leak-app (PID: 673) has terminated.
```

나머지 줄은 모두 `0.0%`다. 앱이 CPU를 계속 쓰지 않고 약 3초마다 짧게 쓰기 때문이다. 같은 동안 메모리는 14.0~16.7MB로 늘지 않았다.

### 앱 로그: 부하 상승과 종료

```text
2026-12-24 14:38:58,554 [INFO] [CpuWorker] Current Load: 5.00%
2026-12-24 14:39:11,048 [INFO] [CpuWorker] Current Load: 17.27%
2026-12-24 14:39:20,413 [INFO] [CpuWorker] Current Load: 36.37%
2026-12-24 14:39:26,663 [INFO] [CpuWorker] Current Load: 46.75%
2026-12-24 14:39:29,790 [INFO] [CpuWorker] Current Load: 53.97%
2026-12-24 14:39:29,895 [CRITICAL] [CpuWorker] CPU Threshold Violated! (53.970000000000006%).

>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<

Terminated
```

`script`가 기록한 종료 코드는 `143`이다.

## 3. Root Cause Analysis (원인 분석)

### 확인된 사실

- **부하가 한 번도 줄지 않고 올라갔다.** 앱 로그의 부하는 약 3.1초마다 0.4~8.2%p씩 올라 5.00%에서 53.97%가 됐다.
- **앱의 워치독이 종료했다.** 종료 코드 143은 128 + 15이므로 `SIGTERM`(15번 시그널)으로 끝났다는 뜻이다. 종료 직전 로그에도 `WATCHDOG`과 `SIGTERM`이 남아 있다.
- **설정한 60%에 닿기 전에 종료됐다.** 따라서 `CPU_MAX_OCCUPY`는 종료 기준이 아니다.

### 추정

`CPU_MAX_OCCUPY`는 앱이 부하를 어디까지 올릴지 정하는 **상한**이고, 워치독의 종료 기준은 그와 별개로 **50% 근처에 고정**된 것으로 보인다.

| 근거 | 내용 |
|---|---|
| 상한으로 본 이유 | 50으로 실행하면 50.00%에서 `Peak reached`를 남기고 부하를 낮춤 |
| 종료 기준의 범위 | 50.00%에서는 계속 실행됐고 53.97%에서는 종료됨 |
| 50% 근처로 본 이유 | 60으로 실행하면 앱이 `WARNING: Recommend Under 50%`를 출력함 |

즉 상한(60%)이 종료 기준보다 높게 설정되어, 부하가 상한에 닿기 전에 종료 기준을 넘은 것이 종료의 원인으로 보인다.

부하가 왜 계속 올라가는지는 외부에서 잰 값과 로그만으로는 알 수 없다. 확인하려면 소스 코드나 CPU 프로파일이 필요하다.

### 관련 OS 동작 원리

- 코어 하나는 한 번에 스레드 하나만 실행한다. 실행할 스레드가 코어보다 많으면 커널의 스케줄러가 CPU 시간을 나눠 주고, 나머지는 차례를 기다린다.
- 한 프로세스가 CPU를 계속 쓰려고 하면 다른 프로세스가 기다리는 시간이 길어져 응답이 늦어진다. 이것이 CPU 과점유가 다른 서비스에까지 영향을 주는 원리다.
- 워치독은 그렇게 되기 전에 앱 하나를 종료해 시스템을 보호하는 장치로 볼 수 있다. 사용량을 줄이는 제한이 아니라 종료다.
- `SIGTERM`은 종료 요청이라 프로세스가 받아서 정리한 뒤 끝낼 수 있다. OOM 사례의 `SIGKILL`(137)은 프로세스가 처리할 수 없다.

**이번 실험에서 시스템이 실제로 느려진 것은 확인하지 않았다.** 앱은 약 3초마다 짧게만 CPU를 썼고 코어가 15개라서 다른 프로세스에 준 영향은 작았을 것으로 추정한다. 시스템 전체 CPU 사용률은 기록하지 않았다.

### 앱 로그와 관제 값이 다른 이유

관제한 최댓값은 40.0%로, 앱 로그의 53.97%보다 작다.

- **종료 순간을 재지 못했다.** 앱은 53.97%를 기록하고 약 0.1초 뒤 종료를 시작했다. `monitor.sh`는 한 번 재는 데 약 1초가 걸려서, 재는 도중 앱이 끝나면 그 값을 기록하지 않는다.
- **값이 나뉘어 잡힐 수 있다.** 한 번의 CPU 사용이 0.1초 구간 두 개에 걸치면 각 구간의 값은 실제보다 작아진다.

그래서 관제 로그는 상승 추세를 보는 데 쓰고, 최대 부하는 앱 로그로 비교했다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

`CPU_MAX_OCCUPY`를 60에서 50으로 낮췄다. 나머지 두 설정은 그대로 두었다.

### Before & After

| | Before | After |
|---|---|---|
| `CPU_MAX_OCCUPY` | 60% | 50% |
| 앱의 설정 점검 | `WARNING: Recommend Under 50%` | `OK` |
| CPU 작업 시작 ~ 끝 (UTC) | 14:38:58 ~ 14:39:29 | 14:41:47 ~ 14:43:57 |
| 실행 시간 | 약 31초 | 약 130초 (관찰을 마치고 직접 종료) |
| 앱 로그의 최대 부하 | 53.97% | 50.00% |
| 최대 부하에 도달했을 때 | `CPU Threshold Violated!` | `Peak reached` 후 부하를 낮추고 계속 실행 |
| 종료 방식 | 워치독의 `SIGTERM` (143) | `Ctrl+C`로 직접 종료 (0) |

After에서는 50%에 두 번 도달했고, 두 번 모두 종료되지 않고 부하를 낮췄다. 첫 번째 도달 때의 로그는 다음과 같다.

```text
2026-12-24 14:42:18,706 [INFO] [CpuWorker] Current Load: 49.69%
2026-12-24 14:42:20,827 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-12-24 14:42:24,956 [INFO] [CpuWorker] Current Load: 46.69%
2026-12-24 14:42:48,957 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

### 해석

- 늦게 종료된 것이 아니라 **최대 부하에 도달했을 때의 동작이 달라졌다.** 60에서는 종료됐고 50에서는 부하를 낮췄다.
- 부하를 낮춘 것은 로그로 볼 때 앱의 `CpuWorker`다. CPU나 커널이 건 스로틀링이라는 근거는 없다.
- 부하는 5%까지 내려간 뒤 다시 올라갔다. 따라서 이 조치는 최대 부하가 종료 기준을 넘지 않게 제한한 **완화 조치**이고, 부하가 올라가는 원인을 해결한 것은 아니다.

### 이 비교의 한계

- 설정은 하나만 바꿨지만 앱이 한 일은 같지 않았다. After에서는 `Scheduler`와 `MemoryWorker`도 실행됐고, Before에는 두 로그가 없다.
- 각 설정의 기록은 한 번씩이고, After는 약 130초만 관찰했다.

### 추가 제안

- 50은 종료 기준과 거의 붙어 있으므로 실제 운영에서는 더 낮은 값을 쓴다. 이때 처리량이 줄어드는지도 함께 확인한다.
- 부하가 종료 기준에 가까워지면 종료하기 전에 먼저 부하를 낮추게 한다.
- `CPU_MAX_OCCUPY`가 종료 기준보다 높으면 경고만 하지 않고 시작을 막거나 값을 낮춘다.
- 소스 코드나 CPU 프로파일로 부하가 계속 올라가는 원인을 확인한다.
