FROM node:lts@sha256:6d0ae40489ede3f88e546051a5cfb39e4f84390909f8966590da1956b37ad65c

RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates jq \
    && rm -rf /var/lib/apt/lists/* \
    && npm install --global @github/copilot@1.0.117 @anthropic-ai/claude-code@2.1.333 \
    && npm install --global --ignore-scripts @earendil-works/pi-coding-agent@1.7.0 \
    && npm cache clean --force

# sops, so the `secrets` command (utility/secrets, mounted by the launcher) works inside.
ARG SOPS_VERSION=3.13.3
RUN set -eu; arch=$(dpkg --print-architecture); \
    case "$arch" in \
        amd64) sha=e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b ;; \
        arm64) sha=53b0abacd38ef1b12a66d6c100956691b9cefce018d91f81e73ddf7438b94d77 ;; \
        *) echo "no sops build for $arch" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /usr/local/bin/sops "https://github.com/getsops/sops/releases/download/v${SOPS_VERSION}/sops-v${SOPS_VERSION}.linux.${arch}"; \
    echo "$sha  /usr/local/bin/sops" | sha256sum -c -; \
    chmod 755 /usr/local/bin/sops

ARG AGENT_UID=1000
ARG AGENT_GID=1000
RUN set -eu; \
    getent group "$AGENT_GID" >/dev/null || groupadd -g "$AGENT_GID" agent; \
    usermod -u "$AGENT_UID" -g "$AGENT_GID" -d /home/agent node; \
    install -d -o "$AGENT_UID" -g "$AGENT_GID" -m 0700 /home/agent
ENV HOME=/home/agent
USER node
WORKDIR /workspace
