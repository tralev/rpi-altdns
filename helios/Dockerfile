# Helios: Ethereum light client. Checks every answer from the (untrusted)
# execution RPC against the beacon chain, so .eth lookups are verified.
FROM debian:trixie-slim
ARG TARGETARCH
ARG HELIOS_VERSION=0.12.2
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
# sha256 of helios_linux_<arch>.tar.gz, from GitHub's release asset digests
RUN set -eu; cd /tmp; \
    case "$TARGETARCH" in \
      arm64) S=367117762191a27636969c79338c35fa51796966c69a07f9b87f84515e22bdd5 ;; \
      amd64) S=1fd773576b54040cd2c6e28d1f5b4103b0bbc22fffe77344ffea8fe9b8f108d8 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSLo h.tgz "https://github.com/a16z/helios/releases/download/${HELIOS_VERSION}/helios_linux_${TARGETARCH}.tar.gz"; \
    echo "${S}  h.tgz" | sha256sum -c -; \
    tar --no-same-owner -xzf h.tgz; install -m 0755 helios /usr/local/bin/helios; rm -rf /tmp/*; \
    helios --version || true
RUN useradd --system --uid 10013 --create-home --home-dir /home/helios helios \
 && install -d -o helios -g helios /data
COPY start.sh /usr/local/bin/start-helios
RUN sed -i 's/\r$//' /usr/local/bin/start-helios && chmod 0755 /usr/local/bin/start-helios
USER helios
EXPOSE 8545
# Execution RPC is untrusted (answers are proven); consensus RPC supplies
# signed beacon light-client data. lightclientdata.org (Helios's default)
# was down on 2026-12-12, so PublicNode's beacon API is used.
ENV EXECUTION_RPC=https://ethereum-rpc.publicnode.com \
    CONSENSUS_RPC=https://ethereum-beacon-api.publicnode.com
CMD ["start-helios"]
