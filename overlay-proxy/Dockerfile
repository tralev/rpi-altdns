# HTTP proxy (privoxy, :8118) + SOCKS5 proxy (microsocks, :1080), both
# Debian packages. Runs inside the Yggdrasil pod, so it can reach 200::/7.
FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      privoxy microsocks tini \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10020 --no-create-home proxy-user
COPY --chmod=644 privoxy.conf /etc/privoxy/altdns.conf
COPY start.sh /usr/local/bin/start-proxies
RUN sed -i 's/\r$//' /etc/privoxy/altdns.conf /usr/local/bin/start-proxies \
 && chmod 0755 /usr/local/bin/start-proxies
USER proxy-user
EXPOSE 1080 8118
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["start-proxies"]
