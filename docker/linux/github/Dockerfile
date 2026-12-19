FROM ghcr.io/actions/actions-runner:latest
ARG UID=1001
ARG GID=1001
USER root
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates gnupg git-lfs zip xz-utils build-essential cmake python3 python3-pip python3-venv \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
    && echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y --no-install-recommends docker-compose-plugin \
    && rm -rf /var/lib/apt/lists/*
RUN if [ "$UID" != 0 ] && [ "$(id -u runner)" != "$UID" ]; then \
      o=$(getent passwd "$UID" | cut -d: -f1); [ -z "$o" ] || userdel "$o"; usermod -u "$UID" runner; fi \
    && if [ "$GID" != 0 ] && [ "$(id -g runner)" != "$GID" ]; then \
      getent group "$GID" >/dev/null || groupmod -g "$GID" runner; usermod -g "$GID" runner; fi \
    && chown -R runner: /home/runner
COPY lang/ /lang/
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
USER runner
WORKDIR /home/runner
VOLUME /data
ENTRYPOINT ["/entrypoint.sh"]
