# Mycelium (ThreeFold): end-to-end encrypted IPv6 overlay, addresses in
# 400::/7. Static release binary, checked against its SHA-256 (GitHub
# release digest). Runs in the overlay pod, so the proxy reaches 400::/7.
FROM debian:trixie-slim AS fetch
ARG TARGETARCH
ARG MYC_VERSION=v0.7.10
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
RUN case "$TARGETARCH" in \
      arm64) A=aarch64; S=b87d8f9fc84dc99eff90397d62881747e241914eb9d54514becb1dc6d223e254 ;; \
      amd64) A=x86_64;  S=d10982b2f13c6f2a3d0ed38eac7d7d06effcce11883b2d69bac9f9fd967845e9 ;; \
      *) echo "unsupported architecture $TARGETARCH" >&2; exit 1 ;; \
    esac \
 && curl -fsSL -o /tmp/m.tgz "https://github.com/threefoldtech/mycelium/releases/download/${MYC_VERSION}/mycelium-${A}-unknown-linux-musl.tar.gz" \
 && echo "${S}  /tmp/m.tgz" | sha256sum -c - \
 && tar xzf /tmp/m.tgz -C /usr/local/bin mycelium \
 && /usr/local/bin/mycelium --version

FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends iproute2 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=fetch /usr/local/bin/mycelium /usr/local/bin/mycelium
COPY --chmod=755 start.sh /usr/local/bin/start-mycelium
RUN sed -i 's/\r$//' /usr/local/bin/start-mycelium
CMD ["start-mycelium"]
