# Freedom Names (.fn) normal node, from the official release, checksum-verified.
FROM debian:trixie-slim
ARG TARGETARCH
ARG FN_VERSION=0.10.0
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      curl ca-certificates bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*
# the release's SHA256SUMS covers both arm64 and amd64
RUN set -eu; cd /tmp; \
    case "$TARGETARCH" in arm64|amd64) ;; *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; esac; \
    a="freedom-names-${FN_VERSION}-linux-${TARGETARCH}.tar.gz"; \
    base="https://github.com/FreedomNames/FreedomNames/releases/download/${FN_VERSION}"; \
    curl -fsSLO "$base/$a"; curl -fsSLO "$base/SHA256SUMS"; \
    grep -E "^[0-9a-f]{64}  ${a}\$" SHA256SUMS | sha256sum -c -; \
    tar --no-same-owner -xzf "$a" freedom-names; \
    install -m 0755 freedom-names /usr/local/bin/freedom-names; \
    rm -f /tmp/*; freedom-names --version
RUN useradd --system --uid 10010 --create-home --home-dir /home/freedom freedom \
 && install -d -o freedom -g freedom -m 0700 /home/freedom/.freedom
USER freedom
WORKDIR /home/freedom
# DNS on 8053 for Pi-hole; non-.fn lookups go to our Unbound, not 1.1.1.1.
# Content (own + others' hosted) lives in RAM (tmpfs /cache).
ENV FREEDOM_DNS_ADDR=:8053 \
    FREEDOM_UPSTREAM_DNS=172.30.53.3:53 \
    FREEDOM_DNS_RECURSION=local \
    FREEDOM_CONTENT_DIR=/cache/content \
    FREEDOM_CONTENT_HOST_BUDGET=768M
EXPOSE 8053/udp 8053/tcp
CMD ["freedom-names"]
