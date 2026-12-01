FROM node:lts-bookworm-slim@sha256:c54438ba7af5c051f986abcbd084d07111a0c442343f3c27941806a4dddcb57c

RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && npm install --global @github/copilot@1.0.117 @anthropic-ai/claude-code@2.1.333 \
    && npm install --global --ignore-scripts @earendil-works/pi-coding-agent@1.7.0 \
    && npm cache clean --force

ARG AGENT_UID=1000
ARG AGENT_GID=1000
RUN set -eu; \
    getent group "$AGENT_GID" >/dev/null || groupadd -g "$AGENT_GID" agent; \
    usermod -u "$AGENT_UID" -g "$AGENT_GID" -d /home/agent node; \
    install -d -o "$AGENT_UID" -g "$AGENT_GID" -m 0700 /home/agent
ENV HOME=/home/agent
USER node
WORKDIR /workspace
