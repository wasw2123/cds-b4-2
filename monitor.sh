#!/usr/bin/env bash

APP_NAME="agent-leak-app"

PID=$(pgrep -n "$APP_NAME")
TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")

if [ -z "$PID" ]; then
    echo "[$TIMESTAMP] PROCESS: $APP_NAME is not running."
    exit 1
fi

while kill -0 "$PID" 2>/dev/null; do
    CPU_USAGE=$(LC_ALL=C top -bn11 -d 0.1 -p $PID | awk -v pid="$PID" '$1==pid {n++; if (n>1 && $9>max) max=$9} END {printf "%.1f", max}')
    kill -0 "$PID" 2>/dev/null || break

    TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")
    USED_MEM=$(ps -o rss= -p $PID | awk '{print $1/1024}')
    MEM_USAGE=$(awk -v used="$USED_MEM" -v limit="$MEMORY_LIMIT" 'BEGIN {printf "%.1f", used / limit * 100}')
    DISK_USAGE=$(df -P / | awk 'NR==2 {gsub(/%/, "", $5); print $5}')
    echo "[$TIMESTAMP] PROCESS: $APP_NAME (PID: $PID) CPU: $CPU_USAGE% | MEM: $MEM_USAGE% USED: $USED_MEM MB | DISK: $DISK_USAGE%"
done

TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")
echo "[$TIMESTAMP] PROCESS: $APP_NAME (PID: $PID) has terminated."
