# WebOne: HTTP/1.x proxy for old browsers (official .deb, sha256-pinned).
FROM debian:trixie-slim
ARG TARGETARCH
ARG WO_VER=0.19.1
# address of this machine, shown in pages WebOne makes itself (from .env)
ARG LAN_IP
RUN set -eu; \
    case "$TARGETARCH" in \
      arm64) WO_SHA=37c7701736c63fc77b068e0178906cd74f984eda95825bb73648182b30a05e72 ;; \
      amd64) WO_SHA=d1db3d5066a4eba78397b80b9b8de89395203ff9d2d8d2d5a7b9916e63c60e33 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl tini; \
    curl -fsSL -o /tmp/webone.deb \
      "https://github.com/atauenis/webone/releases/download/v${WO_VER}/webone.${WO_VER}.linux-${TARGETARCH}.deb"; \
    echo "${WO_SHA}  /tmp/webone.deb" | sha256sum -c -; \
    apt-get install -y --no-install-recommends /tmp/webone.deb; \
    apt-get purge -y curl; apt-get autoremove -y; \
    rm -rf /var/lib/apt/lists/* /tmp/webone.deb
# Port 8180; pages it makes itself name this machine; log to the console only.
RUN test -n "$LAN_IP" \
 && sed -i -e 's/^Port=.*/Port=8180/' \
           -e "s/^DefaultHostName=.*/DefaultHostName=${LAN_IP}/" \
           -e 's/^AppendLogFile=/;AppendLogFile=/' /etc/webone.conf \
 && useradd -r -u 10040 -d /tmp -s /usr/sbin/nologin webone \
 && chown -R webone:webone /etc/webone.conf.d
ENV HOME=/tmp OPENSSL_CONF=/etc/webone.conf.d/openssl_webone.cnf
USER webone
EXPOSE 8180
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/webone"]
