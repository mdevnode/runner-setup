FROM ubuntu:24.04
ARG RUNNER_VERSION
ARG ARCH=x64
ARG UID=1000
ARG GID=1000
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg git git-lfs jq zip unzip tar xz-utils sudo build-essential cmake python3 python3-pip python3-venv \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
    && echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y --no-install-recommends docker-ce-cli docker-compose-plugin docker-buildx-plugin \
    && rm -rf /var/lib/apt/lists/*
# Сначала убрать пользователя с таким UID (в ubuntu:24.04 это ubuntu 1000): userdel -r удаляет и его группу,
# поэтому группу проверяем и создаём уже после него.
RUN (getent passwd $UID >/dev/null && userdel -r "$(getent passwd $UID | cut -d: -f1)" 2>/dev/null || true) \
    && (getent group $GID >/dev/null || groupadd -g $GID runner) \
    && useradd -m -u $UID -g $GID -s /bin/bash runner \
    && echo 'runner ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/runner
WORKDIR /actions-runner
RUN curl -fsSL "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-${ARCH}-${RUNNER_VERSION}.tar.gz" | tar -xz \
    && ./bin/installdependencies.sh && chown -R $UID:$GID /actions-runner
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
USER runner
VOLUME /data
ENTRYPOINT ["/entrypoint.sh"]
