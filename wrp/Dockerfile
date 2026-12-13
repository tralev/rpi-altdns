# WRP (Web Rendering Proxy): release binary (sha256 from the release's
# checksums.txt) + Debian's Chromium.
FROM debian:trixie-slim
ARG TARGETARCH
ARG WRP_VER=4.14.5
RUN set -eu; \
    case "$TARGETARCH" in \
      arm64) WRP_SHA=16aec0c7d56e41f08692d90d8736166e9e3470b47d3ed0710d2909bb99033eaf ;; \
      amd64) WRP_SHA=8286d1d0a62eae23b32e006638c3436aee9a6ffeab8157af8b99c24ef1a95529 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl tini chromium \
      fonts-dejavu-core fonts-liberation fonts-noto-color-emoji; \
    curl -fsSL -o /tmp/wrp.tgz \
      "https://github.com/tenox7/wrp/releases/download/${WRP_VER}/wrp_${WRP_VER}_linux_${TARGETARCH}.tar.gz"; \
    echo "${WRP_SHA}  /tmp/wrp.tgz" | sha256sum -c -; \
    tar xzf /tmp/wrp.tgz -C /usr/local/bin wrp; \
    apt-get purge -y curl; apt-get autoremove -y; \
    rm -rf /var/lib/apt/lists/* /tmp/wrp.tgz
# Chromium's own sandbox cannot start inside Docker's default seccomp
# profile; the container (no capabilities, memory cap) is the boundary.
RUN printf '#!/bin/sh\nexec /usr/bin/chromium --no-sandbox "$@"\n' > /usr/local/bin/chromium-nosb \
 && chmod 755 /usr/local/bin/chromium-nosb \
 && useradd -r -u 10041 -d /tmp -s /usr/sbin/nologin wrp
ENV HOME=/tmp
USER wrp
EXPOSE 8181
ENTRYPOINT ["/usr/bin/tini", "--"]
# no self-update / version checks against GitHub
CMD ["wrp", "-l", ":8181", "-b", "/usr/local/bin/chromium-nosb", "-archaic", "", "-vercheck", ""]
