# 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

장애를 일으키는 프로그램 `agent-leak-app`을 격리된 환경에서 실행하고, 관제 데이터와 로그로 원인을 추론해 GitHub Issue 형태의 리포트로 정리한 미션 결과물이다.

| 제출물 | 리포트 | 한 줄 결론 |
|---|---|---|
| 필수 1. OOM | [reports/oom.md](reports/oom.md) | 메모리가 한도를 넘자 앱의 `MemoryGuard`가 스스로 종료했다 |
| 필수 2. CPU 과점유 | [reports/cpu.md](reports/cpu.md) | CPU 부하가 기준을 넘자 앱의 워치독이 종료했다 |
| 필수 3. 교착상태 | [reports/deadlock.md](reports/deadlock.md) | 두 스레드가 서로의 락을 기다려 앱이 멈췄다 |
| 보너스. 스케줄링 추론 | [reports/scheduling.md](reports/scheduling.md) | 실행에 따라 FCFS, Priority, Round-Robin으로 보이는 순서가 나타났다 |
| 운영 개선안 | [reports/operations.md](reports/operations.md) | 치명도는 메모리, 교착상태, CPU 순이고 알림 조건과 처리 순서를 정했다 |
| 회고 | [reports/retrospective.md](reports/retrospective.md) | 다르게 할 점, 문서화, 자동화 계획을 정리했다 |

**목차**: [1. 미션 소개](#1-미션-소개) · [2. 수행 과정](#2-수행-과정) · [3. 장애 분석 결과](#3-장애-분석-결과) · [4. 보너스](#4-보너스-스케줄링-추론) · [5. 운영 개선안](#5-운영-개선안) · [6. 요구사항 대조](#6-요구사항-대조) · [7. 실행 방법](#7-실행-방법) · [8. 저장소 구성](#8-저장소-구성) · [9. 한계](#9-한계) · [10. 회고와 자동화 계획](#10-회고와-자동화-계획)

---

## 1. 미션 소개

### 배경

서버에 장애가 났을 때 기록 없이 재부팅부터 하면 원인을 알 수 없게 되고 같은 장애가 반복된다. 이 미션은 "프로그램이 꺼졌다"는 결과에서 멈추지 않고, **증거를 모아 원인을 추론하고 다른 개발자가 이해할 수 있는 리포트로 남기는 것**을 요구한다.

### 다루는 장애

| 장애 | 뜻 |
|---|---|
| OOM (Out Of Memory) | 메모리 사용량이 계속 늘어 한도를 넘음 |
| CPU 과점유 (CPU Spike) | 한 프로세스가 CPU를 지나치게 많이 사용함 |
| 교착상태 (Deadlock) | 스레드들이 서로가 쥔 자원을 기다려 아무도 진행하지 못함 |

### 해야 할 것

1. 제공된 앱이 시작할 수 있는 리눅스 환경을 만든다.
2. 앱의 자원 사용량을 기록하는 `monitor.sh`로 장애를 관측한다.
3. 장애마다 환경변수를 바꿔 조치 전후를 비교한다.
4. 현상, 증거, 원인, 조치와 검증을 담은 리포트를 3건 작성한다.
5. (보너스) 로그의 실행 순서로 스케줄링 방식을 추론한다.

### 제약

- `ps`, `top`, `kill` 같은 리눅스 표준 명령으로 분석한다.
- 앱의 디컴파일과 리버스 엔지니어링은 금지다. 그래서 **밖에서 관측한 것만으로** 추론했고, 확인한 사실과 추정을 구분해 적었다.

미션 원문은 [docs/mission-original.md](docs/mission-original.md)에 있다.

---

## 2. 수행 과정

| 단계 | 한 일 | 결과물 |
|---|---|---|
| 0. 환경 준비 | 앱의 시작 조건(일반 사용자, 디렉터리, 키 파일, 환경변수)을 Docker 이미지로 구성 | [Dockerfile](Dockerfile), [evidence/boot/](evidence/boot/) |
| 1. 관제 도구 | CPU, 메모리, 디스크를 앱이 끝날 때까지 기록하는 스크립트 작성 | [monitor.sh](monitor.sh) |
| 2. OOM | `MEMORY_LIMIT` 256과 300 비교 | [evidence/oom/](evidence/oom/) |
| 3. CPU 과점유 | `CPU_MAX_OCCUPY` 60과 50 비교 | [evidence/cpu/](evidence/cpu/) |
| 4. 교착상태 | `MULTI_THREAD_ENABLE` `true`와 `false` 비교. 멈춘 동안 스레드 상태를 두 번 기록 | [evidence/deadlock/](evidence/deadlock/) |
| 5. 리포트 | 원본 로그를 근거로 장애 3건 정리 | [reports/](reports/) |
| 보너스 | 같은 설정으로 10번 실행해 순서 비교 | [evidence/bonus/](evidence/bonus/) |

### 실험 방법

장애마다 **설정을 하나만 바꾸고** 나머지는 그대로 두었다. 앱의 출력은 `script`로, 관제 값은 `monitor.sh`로 저장했다.

| 실험 | `MEMORY_LIMIT` | `CPU_MAX_OCCUPY` | `MULTI_THREAD_ENABLE` |
|---|---|---|---|
| OOM Before → After | **256 → 300** | 10 | `false` |
| CPU Before → After | 300 | **60 → 50** | `false` |
| 교착상태 Before → After | 300 | 50 | **`true` → `false`** |
| 스케줄링 (10회) | 512 | 50 | `false` |

### 진행하며 해결한 문제

| 문제 | 원인 | 해결 |
|---|---|---|
| 앱을 켤 때마다 PID가 다르고, 같은 이름의 프로세스가 두 개 보임 | 앱이 부모와 자식 프로세스로 실행되고 실제 작업은 자식이 함 | `pgrep -n`으로 가장 최근에 생긴 프로세스를 골라 측정 |
| 앱 로그에서는 CPU 부하가 오르는데 관제 값은 거의 0% | 앱이 약 3초마다 짧게만 CPU를 써서 1초 평균에 묻힘 | 0.1초씩 10번 재고 그중 최댓값을 기록하도록 `monitor.sh` 수정 |
| "멈췄다"를 한 번의 기록으로는 보일 수 없음 | 한 시점의 값으로는 변화가 없다는 것을 알 수 없음 | 21초 간격으로 스레드 상태와 로그 크기를 두 번 기록해 비교 |
| 스케줄링 순서가 처음 저장한 로그들과 다르게 나옴 | 실행에 따라 순서가 달라짐 | 컨테이너를 매번 새로 만들어 10번 반복 실행 |

---

## 3. 장애 분석 결과

### 한눈에 비교

| | OOM | CPU 과점유 | 교착상태 |
|---|---|---|---|
| 프로세스 | 종료됨 | 종료됨 | **살아 있음** |
| 메모리 | 계속 증가 | 늘지 않음 | 늘지 않음 |
| CPU (관제) | 0~1% | 최대 40.0%까지 상승 | 0.0% |
| 종료 코드 | 137 (`SIGKILL`) | 143 (`SIGTERM`) | 스스로 끝나지 않음 |
| 핵심 로그 | `Memory limit exceeded` | `CPU Threshold Violated!` | `WAITING ... BLOCKED` |
| 조치 | 한도를 올림 | 부하의 상한을 낮춤 | 동시 처리를 끔 |

세 조치는 모두 증상을 피한 **임시 조치**다. 근본적인 해결 방안은 각 리포트의 4장에 제안으로 적었다([OOM](reports/oom.md#추가-제안), [CPU](reports/cpu.md#추가-제안), [교착상태](reports/deadlock.md#근본-해결-제안)).

### 3-1. OOM

자세한 내용은 [reports/oom.md](reports/oom.md)에 있다.

**현상**: 메모리가 약 3초마다 25MB씩 늘다가 약 32초 뒤 앱이 종료됐다.

```text
2026-12-24 07:54:25,742 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-12-24 07:54:25,743 [CRITICAL] [MemoryGuard] Self-terminating process 31 to prevent system instability.
```

**원인**: 메모리가 해제되지 않고 쌓여 한도를 넘었다. 종료 코드 137은 커널의 OOM Killer가 종료했을 때도 나오지만, 앱이 자기 PID를 지목한 로그가 있어 앱의 보호 정책에 의한 종료로 판단했다. 메모리 누수인지 늦게 비우는 캐시인지는 밖에서 관측한 것만으로 확정할 수 없다.

| | Before (256MB) | After (300MB) |
|---|---|---|
| 실행 시간 | 약 32초 후 종료 | 약 83초 (직접 종료) |
| 한도에 도달했을 때 | 스스로 종료 | 메모리를 정리하고 계속 실행 |

### 3-2. CPU 과점유

자세한 내용은 [reports/cpu.md](reports/cpu.md)에 있다.

**현상**: CPU 부하가 5%에서 계속 올라 53.97%가 되자 앱이 종료됐다.

```text
2026-12-24 14:39:29,790 [INFO] [CpuWorker] Current Load: 53.97%
2026-12-24 14:39:29,895 [CRITICAL] [CpuWorker] CPU Threshold Violated! (53.970000000000006%).

>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
```

**원인**: 앱이 올릴 부하의 상한(60%)이 워치독의 종료 기준(50% 근처로 추정)보다 높아서, 상한에 닿기 전에 종료됐다. 오류로 꺼진 것이 아니라 과점유를 막는 보호 조치다.

| | Before (60%) | After (50%) |
|---|---|---|
| 실행 시간 | 약 31초 후 종료 | 약 130초 (직접 종료) |
| 최대 부하에 도달했을 때 | 53.97%에서 종료 | 50.00%에서 부하를 낮추고 계속 실행 |

### 3-3. 교착상태

자세한 내용은 [reports/deadlock.md](reports/deadlock.md)에 있다.

**현상**: 앱을 켜고 약 9초 뒤 로그가 멈췄다. 프로세스는 약 51초가 지나도 남아 있었고 CPU는 계속 0.0%였다.

```text
2026-12-25 01:04:39,165 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
2026-12-25 01:04:39,168 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

**원인**: 스레드 1은 A를 쥐고 B를, 스레드 2는 B를 쥐고 A를 기다렸다. 둘 다 쥔 락을 놓지 않으므로 이 대기는 스스로 끝나지 않는다(순환 대기).

```mermaid
graph LR
    A["Shared_Memory_A"] -->|쥐고 있음| T1(["Worker-Thread-1"])
    T1 -->|기다림| B["Socket_Pool_B"]
    B -->|쥐고 있음| T2(["Worker-Thread-2"])
    T2 -->|기다림| A
```

| | Before (`true`) | After (`false`) |
|---|---|---|
| 로그 | 약 9초 만에 멈춤 | 직접 종료할 때까지 약 47초 동안 계속 나옴 |
| 락을 기다리는 스레드 | 2개 | 실행된 기록 없음 |

멈춘 스레드의 커널 스택도 모두 락을 기다리는 `futex_wait`에서 제한 시간 없이 멈춰 있었다.

근본적으로는 모든 스레드가 **같은 순서로 락을 얻게** 하고, 타임아웃과 재시도로 보완하는 방법을 제안했다.

---

## 4. 보너스: 스케줄링 추론

자세한 내용은 [reports/scheduling.md](reports/scheduling.md)에 있다.

같은 설정으로 10번 실행했고, 등록 순서는 모두 A, B, C였다.

| 실행 순서 | 횟수 | 추론한 방식 | 근거 |
|---|---|---|---|
| A → B → C, 각각 끝까지 | 3 | FCFS | 등록 순서대로, 도중에 바뀌지 않음 |
| B → C → A, 각각 끝까지 | 5 | Priority (비선점형) | 등록 순서와 다르고, 도중에 바뀌지 않음 |
| A → B → C를 번갈아 | 2 | Round-Robin | 약 0.1초마다 `Preempted`되고 `Resumed`됨 |

응답 속도가 중요한 웹 서버에는 Round-Robin이, 처리량이 중요한 배치 서버에는 FCFS가 더 적합하다고 분석했다. 로그에 우선순위 값이 없으므로 FCFS와 Priority는 추정이다.

---

## 5. 운영 개선안

자세한 내용은 [reports/operations.md](reports/operations.md)에 있다.

바로 가기: [탐지 향상](reports/operations.md#1-1-탐지-향상-적용함-짧은-cpu-사용을-놓치지-않게-함) · [알림 조건](reports/operations.md#1-2-알림-조건-제안) · [샘플링 계획](reports/operations.md#1-3-샘플링-계획-1단계는-적용함-2단계와-3단계는-제안) · [치명도](reports/operations.md#2-1-장애별-치명도-메모리--교착상태--cpu-과점유) · [예방 우선순위](reports/operations.md#2-2-예방-우선순위) · [동시 장애 처리 순서](reports/operations.md#3-세-장애가-동시에-났을-때의-처리-순서)

| | 메모리 | 교착상태 | CPU 과점유 |
|---|---|---|---|
| 치명도 순위 | 1 | 2 | 3 |
| 이유 | 서버 전체로 번질 수 있음 | 스스로 회복하지 않고 드러나지도 않음 | 대체로 느려지는 데 그침 |
| 알림 조건 (제안) | `MEMORY_LIMIT`의 70% 초과 | PID는 있는데 15초 넘게 새 로그가 없음 | 25% 이상이 15초 안에 3번 |
| 예방 | 데이터의 최대 크기와 유효 시간 설정 | 락을 얻는 순서 통일 | 부하의 상한을 종료 기준보다 낮게 설정 |

- **탐지 향상**: `monitor.sh`가 1초 평균 대신 0.1초 구간의 최댓값을 기록하도록 바꿨다. 같은 실행에서 관제한 최대 CPU가 5.0%에서 45.5%로 달라졌다.
- **동시 장애 처리 순서**: 공지 → 증거 저장 → 메모리 → 교착상태 → CPU → 복구 확인. 메모리가 고갈되기 직전이면 증거 저장보다 메모리를 먼저 처리한다.

---

## 6. 요구사항 대조

### 필수 증거

| 장애 | 요구한 증거 | 확인할 곳 |
|---|---|---|
| OOM | `monitor.sh`의 메모리 상승 수치 | [before-monitor.log](evidence/oom/before-monitor.log) |
| | 종료 직전과 직후의 로그 | [before.log](evidence/oom/before.log) |
| | `MEMORY_LIMIT` 변경 전후 비교 | [oom.md 4장](reports/oom.md#4-workaround--verification-조치-및-검증) |
| CPU | CPU 사용률이 오르는 구간 | [before-monitor.log](evidence/cpu/before-monitor.log) |
| | 종료 로그 (`WATCHDOG`, `SIGTERM`) | [before.log](evidence/cpu/before.log) |
| | `CPU_MAX_OCCUPY` 변경 전후 비교 | [cpu.md 4장](reports/cpu.md#4-workaround--verification-조치-및-검증) |
| 교착상태 | PID 존재 (`ps -ef`), CPU 정체 (`ps -L`) | [before-state.log](evidence/deadlock/before-state.log) |
| | 마지막 로그 지점 (`WAITING`, `BLOCKED`) | [before.log](evidence/deadlock/before.log) |
| | 멈춘 지점의 스택 | [before-stack.log](evidence/deadlock/before-stack.log) |
| | 스레드와 락의 대기 관계 추론 | [deadlock.md 3장](reports/deadlock.md#3-root-cause-analysis-원인-분석) |
| | `MULTI_THREAD_ENABLE` 변경 전후 비교 | [deadlock.md 4장](reports/deadlock.md#4-workaround--verification-조치-및-검증) |

스택은 미션의 필수 증거는 아니지만 추론을 보강하려고 추가로 수집했다.

### 미션 목표

| 목표 | 이 미션에서 확인한 내용 |
|---|---|
| 메모리 누수가 시스템에 미치는 영향 | 프로세스가 메모리를 돌려주지 않으면 물리 메모리 사용량(RSS)이 계속 늘어난다. 다른 프로세스가 쓸 메모리가 줄고, 심하면 커널이 프로세스를 골라 종료한다. |
| CPU 과점유가 지연을 일으키는 원리 | 코어 하나는 한 번에 스레드 하나만 실행한다. 한 프로세스가 CPU를 오래 쓰면 다른 프로세스가 차례를 기다리는 시간이 길어진다. |
| 교착상태의 개념과 진단 | 상호 배제, 점유 대기, 비선점, 순환 대기가 모두 성립할 때 생긴다. CPU 0%와 대기 상태는 정상 대기에서도 나오므로 스레드별 락 로그로 판단했다. |
| 증거를 근거로 한 장애 전달 | 언제, 어디서, 무엇이, 어떤 조건에서, 어떻게, 왜를 표로 정리하고, 원본 로그와 재현 방법을 함께 남겼다. |

---

## 7. 실행 방법

### 준비

- Docker
- 미션에서 받은 `agent-app-leak.zip`. 제공된 실행 파일이라 저장소에 올리지 않았으므로 저장소의 최상위 폴더에 직접 넣는다.
- `Dockerfile`은 arm64(Apple 칩) 기준이다. Intel 칩에서는 `Dockerfile`과 아래 명령의 실행 파일 이름을 `agent-leak-app-x86`으로 바꾼다.

### 순서

모든 명령은 저장소의 최상위 폴더에서 실행한다.

1. 이미지를 만든다.

   ```bash
   docker build -t b42 .
   ```

2. 컨테이너를 켠다. 아래는 OOM을 재현하는 설정이고, 다른 장애는 [실험 방법](#실험-방법)의 값으로 바꾼다.

   ```bash
   docker run -dit --rm --name b42 -v "$PWD":/work -e MEMORY_LIMIT=256 -e CPU_MAX_OCCUPY=10 -e MULTI_THREAD_ENABLE=false b42
   ```

3. 터미널 1에서 앱을 실행한다.

   ```bash
   docker exec -it b42 /opt/agent/agent-leak-app-arm64
   ```

4. 앱이 켜진 뒤 터미널 2에서 관제를 시작한다.

   ```bash
   docker exec -it b42 /work/monitor.sh
   ```

5. 끝나면 컨테이너를 끈다. `--rm`으로 켰으므로 자동으로 삭제된다.

   ```bash
   docker stop b42
   ```

### monitor.sh 출력 읽기

```text
[2026-12-24 14:39:27] PROCESS: agent-leak-app (PID: 673) CPU: 40.0% | MEM: 5.1% USED: 15.2109 MB | DISK: 1%
```

| 항목 | 뜻 |
|---|---|
| `CPU` | 0.1초씩 10번 잰 사용률 중 최댓값 |
| `MEM` | `MEMORY_LIMIT`에 대한 물리 메모리 사용량의 비율 |
| `USED` | 물리 메모리 사용량(RSS) |
| `DISK` | 루트 파일 시스템(`/`)의 사용률 |

`top` 옵션의 뜻과 사용한 이유는 [cpu.md](reports/cpu.md#측정-명령과-옵션의-뜻)에 있다. 한 줄은 약 1.2초마다 나온다. OOM 기록은 [측정 방법을 바꾸기](reports/operations.md#1-1-탐지-향상-적용함-짧은-cpu-사용을-놓치지-않게-함) 전에 저장한 것이라 간격이 약 2초다.

---

## 8. 저장소 구성

```text
.
├── Dockerfile          실습 환경
├── monitor.sh          관제 스크립트
├── reports/            분석 리포트 4건, 운영 개선안, 회고
├── evidence/           리포트의 근거가 된 원본 로그
│   ├── boot/           앱 시작 확인
│   ├── oom/
│   ├── cpu/
│   ├── deadlock/
│   ├── bonus/          스케줄링 추론
│   └── monitor/        monitor.sh 개선 전후 비교
└── docs/               학습 자료
```

| 문서 | 내용 |
|---|---|
| [concepts.md](docs/concepts.md) | 프로세스, 메모리, CPU, 락, 시그널, 스케줄링 개념 |
| [glossary.md](docs/glossary.md) | 용어집 |
| [mission-guide.md](docs/mission-guide.md) | 단계별 진행 가이드 |
| [mission-original.md](docs/mission-original.md) | 미션 원문 |

---

## 9. 한계

- 소스 코드를 보지 않았으므로 메모리가 쌓이는 이유와 CPU 부하가 오르는 이유는 확정하지 못했다.
- 장애마다 Before와 After 기록은 한 번씩이다.
- 교착상태의 After에서는 Before와 같은 작업이 실행된 기록이 없다. 같은 작업을 교착 없이 끝냈다는 증거는 아니다.
- 기록의 시각은 모두 UTC다.
- 알림 조건은 저장된 로그에 맞춰 정한 값이다. 실제 서비스에 쓰려면 그 서비스의 정상 상태를 먼저 측정해야 한다.

---

## 10. 회고와 자동화 계획

자세한 내용은 [reports/retrospective.md](reports/retrospective.md)에 있다.

- **다르게 할 점**: 실험 전에 측정 도구부터 검증하고, 기록 시점과 파일 이름을 미리 정한다. 결론을 내리기 전에 같은 조건으로 여러 번 실행한다.
- **문서화**: 설정, 저장할 파일 이름, 기록 시점, 끝내는 방법을 실험 전에 표로 적어 둔다.
- **자동화 계획**: 실행부터 저장과 종료까지 한 번에 하는 스크립트를 먼저 만들고, 로그가 멈추면 스레드 상태와 스택을 자동으로 저장하게 한다.
