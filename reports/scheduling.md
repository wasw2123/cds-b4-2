# [Analysis] 스케줄링 추론 - 실행마다 FCFS, Priority, Round-Robin으로 보이는 세 가지 순서가 나타남

이전: [교착상태](deadlock.md) · [README로 돌아가기](../README.md) · 다음: [운영 개선안](operations.md)

## 1. 로그 관찰 개요

`agent-leak-app`을 정상 설정으로 실행하면 `Scheduler`가 작업 3개(`Thread-A`, `Thread-B`, `Thread-C`)를 처리하면서 시각과 진행률을 남긴다. 이 로그로 작업을 고르고 바꾸는 규칙을 추론했다.

| 항목 | 내용 |
|---|---|
| 언제 | 2026-12-25 13:21~13:22 (UTC) |
| 어디서 | Docker 컨테이너 (Ubuntu 22.04, aarch64) |
| 무엇을 | `Thread-A`, `B`, `C`의 실행 순서와 바뀌는 시점 |
| 어떤 조건에서 | `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false` |
| 어떻게 | 실행마다 컨테이너를 새로 만들어 10번 반복 |

여기서 추론한 것은 **앱이 로그로 보여 주는 작업 처리 방식**이다. 리눅스 커널의 CPU 스케줄러와는 별개다.

### 재현 방법

앱은 스스로 끝나지 않으므로 `timeout`으로 8초 뒤 종료한다. 세 작업은 그 전에 끝난다. 저장소의 최상위 폴더에서 실행한다.

```bash
for i in 1 2 3 4 5 6 7 8 9 10; do docker run --rm -e MEMORY_LIMIT=512 -e CPU_MAX_OCCUPY=50 -e MULTI_THREAD_ENABLE=false b42 timeout 8 /opt/agent/agent-leak-app-arm64 > evidence/bonus/new-$i.log 2>&1; done
```

## 2. 증거 자료

10번 모두 등록 순서는 `['Thread-A', 'Thread-B', 'Thread-C']`였지만 실행 모습은 세 가지였다. 아래에서 글자 하나는 그 작업이 남긴 로그 한 줄이다.

| 모습 | 실행 순서 | 횟수 | 파일 |
|---|---|---|---|
| ① | `AAAAA BBBBB CCCCC` | 3 | [new-1](../evidence/bonus/new-1.log), [new-7](../evidence/bonus/new-7.log), [new-9](../evidence/bonus/new-9.log) |
| ② | `BBBBB CCCCC AAAAA` | 5 | [new-2](../evidence/bonus/new-2.log), [new-4](../evidence/bonus/new-4.log), [new-5](../evidence/bonus/new-5.log), [new-8](../evidence/bonus/new-8.log), [new-10](../evidence/bonus/new-10.log) |
| ③ | `AAA BBB CCC AAA BBB CCC A B C` | 2 | [new-3](../evidence/bonus/new-3.log), [new-6](../evidence/bonus/new-6.log) |

### ① 등록 순서대로, 끝까지 실행 (new-1)

작업이 시작하고 끝난 줄만 뽑았다.

```text
2026-12-25 13:21:09,359 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-12-25 13:21:09,575 [INFO] [Thread-A] Task Completed. (100%)
2026-12-25 13:21:09,629 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-12-25 13:21:09,847 [INFO] [Thread-B] Task Completed. (100%)
2026-12-25 13:21:09,901 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-12-25 13:21:10,116 [INFO] [Thread-C] Task Completed. (100%)
```

### ② 등록 순서와 다르게, 끝까지 실행 (new-2)

```text
2026-12-25 13:21:17,571 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-12-25 13:21:17,787 [INFO] [Thread-B] Task Completed. (100%)
2026-12-25 13:21:17,842 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-12-25 13:21:18,061 [INFO] [Thread-C] Task Completed. (100%)
2026-12-25 13:21:18,116 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-12-25 13:21:18,323 [INFO] [Thread-A] Task Completed. (100%)
```

### ③ 끝나기 전에 교체 (new-3)

첫 번째 바퀴와, A가 다시 실행된 부분이다.

```text
2026-12-25 13:21:26,074 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-12-25 13:21:26,127 [INFO] [Thread-A] Calculating... (40%)
2026-12-25 13:21:26,178 [INFO] [Thread-A] Preempted. Progress saved at (40%)
2026-12-25 13:21:26,229 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-12-25 13:21:26,284 [INFO] [Thread-B] Calculating... (40%)
2026-12-25 13:21:26,340 [INFO] [Thread-B] Preempted. Progress saved at (40%)
2026-12-25 13:21:26,395 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-12-25 13:21:26,451 [INFO] [Thread-C] Calculating... (40%)
2026-12-25 13:21:26,505 [INFO] [Thread-C] Preempted. Progress saved at (40%)
2026-12-25 13:21:26,557 [INFO] [Thread-A] Resumed. Calculating... (60%)
```

시작 또는 재개부터 `Preempted`까지의 시간은 다음과 같다.

| 구간 | A | B | C |
|---|---|---|---|
| 첫 번째 바퀴 | 0.104초 | 0.111초 | 0.110초 |
| 두 번째 바퀴 | 0.105초 | 0.105초 | 0.108초 |

세 번째 바퀴에서는 남은 20%만 처리하고 끝나서 `Preempted`가 나오지 않는다.

## 3. 패턴 분석 및 결론

### 두 가지 질문으로 구분

| 모습 | 등록 순서대로 시작하나 | 끝나기 전에 바뀌나 | 추론한 방식 |
|---|---|---|---|
| ① | 예 | 아니오 | **FCFS** |
| ② | 아니오 | 아니오 | **Priority (비선점형)** |
| ③ | 예 | 예 | **Round-Robin** |

### 근거와 배제

- **① FCFS로 추정.** 먼저 등록된 작업을 끝까지 실행하고 다음으로 넘어갔다. 도중에 바뀐 적이 없어 Round-Robin으로 볼 근거가 없다. 다만 우선순위가 A > B > C인 Priority도 똑같은 로그를 남기므로 완전히 배제하지는 못한다.
- **② Priority로 추정.** 먼저 등록된 A가 있는데도 B가 먼저 실행됐으므로 등록 순서를 따르는 FCFS가 아니다. 도중에 바뀌지 않았으므로 Round-Robin도 아니다. 이 모습이 나온 5번 모두 B → C → A였으므로 무작위로 고른 것으로 보기도 어렵다. 다만 로그에 우선순위 값이 없어 직접 확인하지는 못했다.
- **③ Round-Robin.** 끝나지 않은 작업이 `Preempted`되고, A → B → C 순서로 돌아가며 `Resumed`됐다. 한 번에 실행한 시간도 `new-3`과 `new-6`에서 모두 0.104~0.111초로 비슷해서 시간 할당량(time quantum)은 약 0.1초로 추정한다. 끝까지 실행하는 FCFS와 비선점형 Priority는 배제된다.

### 결론

이 앱의 처리 방식은 하나로 고정되어 있지 않다. 설정이 같은 10번의 실행에서 세 모습이 모두 나왔으므로 환경변수 때문에 달라진 것도 아니다. **실행에 따라 세 방식 중 하나로 동작하는 것**으로 추론한다.

### 한계

- 앱이 어떤 기준으로 방식을 고르는지는 로그만으로 알 수 없다. 같은 컨테이너에서 두 번 실행한 [run-512-1](../evidence/bonus/run-512-1.log)과 [run-512-2](../evidence/bonus/run-512-2.log)는 모두 ②였지만, 두 번만으로 규칙이라고 할 수는 없다.
- 각 모습이 나온 횟수는 10번 중의 결과이며 실제 확률이 아니다.
- 세 작업이 거의 동시에 등록됐고 길이도 같아서, 작업이 나중에 도착하거나 길이가 다를 때의 동작은 확인하지 못했다.

## 4. 장단점과 적합한 서비스

### 로그로 비교한 FCFS와 Round-Robin

첫 작업이 시작한 시각을 0초로 두고 `new-1`과 `new-3`을 비교했다.

| | FCFS (`new-1`) | Round-Robin (`new-3`) |
|---|---|---|
| 마지막 작업(C)이 시작한 시각 | 0.542초 | 0.321초 |
| A / B / C가 끝난 시각 | 0.216 / 0.488 / 0.757초 | 0.957 / 1.009 / 1.065초 |
| 전체가 끝난 시각 | 0.757초 | 1.065초 |

Round-Robin은 모든 작업을 빨리 **시작**하지만 전체는 약 0.31초 늦게 **끝났다**. FCFS에는 없는 `Preempted` 단계가 6번 있고, 로그 한 줄마다 약 0.05초가 걸렸기 때문이다. 이 시간은 앱이 로그로 보여 준 값이며, 실제 운영체제의 문맥 교환(context switch) 비용을 잰 것은 아니다.

### 방식별 장단점

| 방식 | 장점 | 단점 | 적합한 서비스 |
|---|---|---|---|
| FCFS | 단순하고 교체가 적어 전체 처리가 빠름 | 긴 작업 뒤의 짧은 작업이 오래 기다림 (호위 효과, convoy effect) | 처리량이 중요한 배치 서버 |
| Priority | 급한 작업을 먼저 처리 | 높은 우선순위의 작업이 계속 들어오면 낮은 작업이 실행되지 못함 (기아 상태, starvation) | 급한 작업이 정해진 서비스 |
| Round-Robin | 모든 작업이 일정 시간 안에 차례를 받음 | 교체 비용이 들고 전체 완료가 늦어짐 | 응답 속도가 중요한 웹 서버 |

### 웹 서버와 배치 서버

10분 걸리는 작업 바로 뒤에 0.1초짜리 작업이 들어온 경우를 생각한다.

- **FCFS**에서는 0.1초짜리 작업이 10분을 기다린다. 사용자가 응답을 기다리는 웹 서버에는 맞지 않는다.
- **Round-Robin**(할당량 0.1초)에서는 작업이 둘뿐일 때 약 0.1초만 기다린다. 할당량 안에 끝나는 짧은 요청은 교체되지 않고, 긴 작업만 나뉘어 실행된다. 그래서 웹 서버에 더 적합하다.
- **배치 서버**에서는 개별 작업의 응답보다 전체가 끝나는 시각이 중요하므로, 교체가 적은 FCFS가 더 적합하다.

### 보완 방법

- **Priority의 기아 상태**는 오래 기다린 작업의 우선순위를 점점 올리는 에이징(aging)으로 막는다.
- **짧은 작업과 긴 작업이 섞인 서비스**에는 다단계 피드백 큐(MLFQ, Multi-Level Feedback Queue)를 고려한다. 작업의 길이는 미리 알기 어려우므로, 일단 실행해 보고 할당량을 다 쓴 작업을 낮은 단계로 내린다. 짧은 작업은 빨리 끝내고 긴 작업은 나누어 처리할 수 있다.

---

이전: [교착상태](deadlock.md) · [README로 돌아가기](../README.md) · 다음: [운영 개선안](operations.md)
