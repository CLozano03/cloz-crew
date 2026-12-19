# Cloz Crew image: bootstrap.sh + herdr, jq, git, python3, Node. No systemd (bootstrap skips jevos).
FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends jq git python3 curl ca-certificates findutils \
    && rm -rf /var/lib/apt/lists/*
# Peer-dep conflict between pi packages makes the pi-vim install fail without this.
ENV npm_config_legacy_peer_deps=true
ENV HOME=/root CLOZ_HOME=/root/.local/state/cloz CLOZ_SKIP_JEVOS=1 PATH=/root/.local/bin:$PATH CLOZ_WEB_HOST=0.0.0.0
# herdr: static binary. Override HERDR_URL with a direct binary URL if the default moves.
ARG HERDR_URL=https://herdr.dev/install.sh
RUN for i in 1 2 3; do curl -fsSL "$HERDR_URL" | sh && break; sleep 2; done && command -v herdr
# Repo is baked at /opt/cloz-crew for bootstrap; mount your project at /work.
COPY . /opt/cloz-crew
RUN /opt/cloz-crew/bootstrap.sh
VOLUME ["/work", "/root/.local/state/cloz"]
WORKDIR /work
EXPOSE 7777
CMD ["herdr"]
