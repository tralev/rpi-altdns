# ALFIS: small blockchain of names (.ygg .anon .srv ...), DNS on :53.
FROM debian:trixie-slim
ARG TARGETARCH
ARG ALFIS_VERSION=v0.10.0
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      curl ca-certificates bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*
# sha256 from the GitHub release asset digests of alfis-linux-<arch>-v0.10.0-nogui
RUN set -eu; cd /tmp; \
    case "$TARGETARCH" in \
      arm64) S=e750b6a0b2bfe8a09a9f5f0ea28418d719853a807740894c3d8c0978f3c09734 ;; \
      amd64) S=bc1206e740ffff6443b24ac62df7cb43a076bb378a643762200ac19576826b04 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSLo alfis "https://github.com/Revertron/Alfis/releases/download/${ALFIS_VERSION}/alfis-linux-${TARGETARCH}-${ALFIS_VERSION}-nogui"; \
    echo "${S}  alfis" | sha256sum -c -; \
    install -m 0755 alfis /usr/local/bin/alfis; rm -f alfis; alfis -v
# Start from the built-in default config, then:
#  - P2P on IPv4 only (no IPv6 in the container), don't advertise ourselves
#  - DNS for Pi-hole on :53; any non-ALFIS name goes to our Unbound,
#    never to AdGuard DoH (the default)
#  - smaller cache
RUN alfis -g > /etc/alfis.toml \
 && sed -i \
      -e 's|^listen = "\[::\]:4244"|listen = "0.0.0.0:4244"|' \
      -e 's|^public = true|public = false|' \
      -e 's|^listen = "127.0.0.3:53"|listen = "0.0.0.0:53"|' \
      -e 's|^forwarders = .*|forwarders = ["172.30.53.3:53"]|' \
      -e 's|^bootstraps = .*|bootstraps = ["172.30.53.3:53"]|' \
      -e 's|^cache_memory_limit_mb = .*|cache_memory_limit_mb = 32|' \
      /etc/alfis.toml \
 && grep -nE '^(listen|public|forwarders|bootstraps|cache_memory_limit_mb|peers|threads|yggdrasil_only) =' /etc/alfis.toml \
 && useradd --system --uid 10022 --create-home --home-dir /data alfis
USER alfis
WORKDIR /data
EXPOSE 53/udp 53/tcp
CMD ["alfis", "-n", "-c", "/etc/alfis.toml", "-w", "/data"]
