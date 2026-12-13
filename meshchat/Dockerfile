# Reticulum MeshChat (web UI for Reticulum/LXMF), built from a pinned commit.
# Frontend built with Debian's nodejs/npm; Python deps (rns, lxmf, aiohttp ...)
# are not packaged in trixie (or too old), so they go in a venv.
ARG MESHCHAT_COMMIT=a6c56ae39cc835a8c5409d8fbb58fb6b5800285f

FROM debian:trixie-slim AS src
ARG MESHCHAT_COMMIT
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates git \
 && rm -rf /var/lib/apt/lists/*
RUN git init -q /m && cd /m \
 && git remote add origin https://github.com/liamcottle/reticulum-meshchat \
 && git fetch -q --depth 1 origin "$MESHCHAT_COMMIT" && git checkout -q FETCH_HEAD

FROM debian:trixie-slim AS frontend
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends nodejs npm ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY --from=src /m /m
WORKDIR /m
RUN npm ci --omit=dev --no-audit --no-fund && npm run build-frontend

FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3 python3-venv ca-certificates tini \
 && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir \
      "rns==1.6.2" "lxmf==1.3.2" "aiohttp==3.14.5" "peewee==3.19.0" "websockets==17.4" \
 && useradd --system --uid 10025 --create-home --home-dir /config meshchat \
 && mkdir -p /config/.reticulum/storage /config/meshchat /lxmd \
 && chown -R meshchat:meshchat /config /lxmd
COPY --from=frontend /m /app
COPY --chmod=755 start.sh /usr/local/bin/start-meshchat
COPY --chmod=755 lxmd-start.sh /usr/local/bin/start-lxmd
RUN sed -i 's/\r$//' /usr/local/bin/start-meshchat /usr/local/bin/start-lxmd
USER meshchat
WORKDIR /app
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["start-meshchat"]
