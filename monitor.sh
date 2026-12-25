#!/usr/bin/env bash

APP_NAME="agent-leak-app"

# pgrep: 이름으로 PID를 찾는다
#   -n  가장 최근에 시작된 프로세스 하나만 고른다 (앱은 부모와 자식으로 실행되고 실제 작업은 자식이 한다)
PID=$(pgrep -n "$APP_NAME")
TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")

if [ -z "$PID" ]; then
    echo "[$TIMESTAMP] PROCESS: $APP_NAME is not running."
    exit 1
fi

# kill -0: 시그널을 보내지 않고 프로세스가 살아 있는지만 확인한다
while kill -0 "$PID" 2>/dev/null; do
    # CPU: 0.1초 구간의 사용률을 10번 재고 가장 큰 값을 남긴다 (앱이 짧게만 CPU를 써서 1초 평균으로는 잘 보이지 않는다)
    #   LC_ALL=C  출력 언어와 숫자 형식을 고정해 awk가 항상 같은 모양을 읽게 한다
    #   -b        배치 모드. 화면을 갱신하지 않고 결과를 글자로 출력해 파이프로 넘길 수 있다
    #   -n11      11번 출력하고 끝낸다. 첫 번째는 0.1초 구간의 값이 아니어서 버리고 10번을 쓴다
    #   -d 0.1    0.1초 간격으로 잰다
    #   -p $PID   이 프로세스만 잰다 (시스템 전체 사용률이 아니다)
    #   awk       PID가 같은 줄에서 9번째 열(%CPU)을 읽고, n>1로 첫 번째를 빼고 최댓값을 구한다
    CPU_USAGE=$(LC_ALL=C top -bn11 -d 0.1 -p $PID | awk -v pid="$PID" '$1==pid {n++; if (n>1 && $9>max) max=$9} END {printf "%.1f", max}')
    kill -0 "$PID" 2>/dev/null || break

    TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")
    # 메모리: ps -o rss= 는 물리 메모리 사용량(KB)만 제목 없이 출력하고, -p 는 PID를 지정한다. 1024로 나누면 MB가 된다
    USED_MEM=$(ps -o rss= -p $PID | awk '{print $1/1024}')
    # MEMORY_LIMIT에 대한 비율(%)
    MEM_USAGE=$(awk -v used="$USED_MEM" -v limit="$MEMORY_LIMIT" 'BEGIN {printf "%.1f", used / limit * 100}')
    # 디스크: df -P 는 파일 시스템 하나를 항상 한 줄로 출력한다. 5번째 열이 사용률이다
    DISK_USAGE=$(df -P / | awk 'NR==2 {gsub(/%/, "", $5); print $5}')
    echo "[$TIMESTAMP] PROCESS: $APP_NAME (PID: $PID) CPU: $CPU_USAGE% | MEM: $MEM_USAGE% USED: $USED_MEM MB | DISK: $DISK_USAGE%"
done

TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")
echo "[$TIMESTAMP] PROCESS: $APP_NAME (PID: $PID) has terminated."
