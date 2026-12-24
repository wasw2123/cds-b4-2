# b4-2 실습 환경
#
# 채우는 방법
#   - 한 번에 빈칸 하나만 한다. "#> "로 시작하는 줄에서 "#> "를 지우고 ____ 를 채운다.
#   - 채울 때마다 아래 두 명령을 실행하고, 그 빈칸의 "확인" 명령으로 결과를 본다.
#       docker build -t b42 .
#       docker run --rm -it b42
#   - 1번과 8번은 이미 채워져 있어서, 지금 상태로도 빌드된다.
#   - 채울 값은 각 빈칸의 설명에 적혀 있다. 다른 문서를 볼 필요 없다.

FROM ubuntu:22.04

# ── 빈칸 1. 도구 설치 (완성됨) ────────────────────────────
# procps: ps, top, free   /   iproute2: ss(포트 확인)   /   unzip: 압축 해제
# 확인: ps --version ; ss -V
RUN apt-get update \
    && apt-get install -y --no-install-recommends procps iproute2 unzip \
    && rm -rf /var/lib/apt/lists/*

# ── 빈칸 2. 일반 사용자 만들기 ────────────────────────────
# 앱은 root로 실행하면 시작하지 않는다. 사용자 이름은 직접 정한다.
# 힌트: useradd 에는 홈 디렉터리까지 만드는 옵션이 있다. (useradd --help)
# 확인: id 사용자이름
RUN useradd -m -s /bin/bash agent_user

# ── 빈칸 3. 앱 넣기 ───────────────────────────────────────
# 압축 파일에는 바이너리가 두 개 있다. 내 CPU에 맞는 것을 고른다.
# 힌트: 컨테이너 안에서 uname -m 을 실행하고, 두 파일 이름과 비교한다.
# 힌트: 실행하려면 파일에 실행 권한이 있어야 한다. (chmod)
# 확인: ls -l /opt/agent
COPY agent-app-leak.zip /tmp/app.zip
RUN unzip /tmp/app.zip -d /opt/agent && rm /tmp/app.zip
RUN chmod +x /opt/agent/agent-leak-app-arm64

# ── 빈칸 4. 고정 환경변수 ─────────────────────────────────
# 실험 중에 바뀌지 않는 값만 여기에 둔다.
# 실험마다 바꾸는 값 3개는 여기에 쓰지 않고 docker run -e 로 넘긴다.
#   (MEMORY_LIMIT, CPU_MAX_OCCUPY, MULTI_THREAD_ENABLE)
# 채울 값: 포트 15034 / 업로드 디렉터리 upload_files / 키 디렉터리 api_keys / 로그 디렉터리 이름은 자유
# 힌트: 한 ENV 명령 안에서 정한 변수는 같은 명령 안에서 아직 쓸 수 없다. 그래서 두 번으로 나눴다.
# 확인: env | grep AGENT
ENV AGENT_HOME=/home/agent_user/agent
ENV AGENT_PORT=15034 \
    AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files \
    AGENT_KEY_PATH=$AGENT_HOME/api_keys \
    AGENT_LOG_DIR=$AGENT_HOME/agent_logs

# ── 빈칸 5. 디렉터리와 키 파일 ────────────────────────────
# 업로드, 키, 로그 디렉터리가 모두 있어야 앱이 시작한다. 빈칸 4의 변수를 그대로 쓴다.
# 채울 값: 키 파일 이름 secret.key / 내용 agent_api_key_test
# 힌트: 중간 디렉터리까지 한 번에 만드는 mkdir 옵션이 있다.
# 힌트: echo 와 printf 는 끝에 붙는 글자가 다르다. 내용을 비교하는 검사라면 차이가 날 수 있다.
# 확인: ls -lR $AGENT_HOME ; od -c 키파일경로
RUN mkdir -p "$AGENT_UPLOAD_DIR" "$AGENT_KEY_PATH" "$AGENT_LOG_DIR"
RUN printf '%s' 'agent_api_key_test' > "$AGENT_KEY_PATH/secret.key"

# ── 빈칸 6. 소유자 바꾸기 ─────────────────────────────────
# 여기까지의 RUN은 모두 root로 실행됐다. 그러면 빈칸 5에서 만든 것의 소유자는 누구인가?
# 힌트: 하위 파일까지 한 번에 소유자를 바꾸는 chown 옵션이 있다.
# 확인: ls -l $AGENT_HOME
RUN chown -R agent_user:agent_user "$AGENT_HOME"

# ── 빈칸 7. 일반 사용자로 전환 ────────────────────────────
# 생각해 보기: 이 줄을 빈칸 2 바로 뒤로 옮기면 몇 번이 실패하는가?
# 확인: whoami ; touch $AGENT_LOG_DIR/test
USER agent_user
WORKDIR ${AGENT_HOME}

# ── 빈칸 8. 기본 명령 (완성됨) ────────────────────────────
# 앱을 바로 실행하지 않고 셸을 켠다. 앱이 종료돼도 셸이 남아 종료 코드(echo $?)를 볼 수 있다.
CMD ["bash"]
