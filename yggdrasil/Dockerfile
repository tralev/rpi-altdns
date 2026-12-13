# Yggdrasil node (Debian package). Owns the "overlay pod" network namespace
# that overlay-proxy (and later session-router) share.
FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      yggdrasil jq iproute2 nftables ca-certificates bind9-dnsutils curl \
 && rm -rf /var/lib/apt/lists/*
COPY start.sh /usr/local/bin/start-yggdrasil
RUN sed -i 's/\r$//' /usr/local/bin/start-yggdrasil && chmod 0755 /usr/local/bin/start-yggdrasil
CMD ["start-yggdrasil"]
