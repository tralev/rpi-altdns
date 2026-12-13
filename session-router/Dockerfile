# Session Router (formerly Lokinet) client, from the Session Foundation apt repo.
# Runs inside the yggdrasil pod so the overlay proxy can reach .loki/.sesh/.snode.
FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl \
 && curl -fsSo /usr/share/keyrings/session-foundation.gpg https://deb.session.foundation/pub.gpg \
 && printf 'Types: deb\nURIs: https://deb.session.foundation\nSuites: trixie\nComponents: main\nSigned-By: /usr/share/keyrings/session-foundation.gpg\n' \
      > /etc/apt/sources.list.d/session.sources \
 && apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends session-router-bin bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*
COPY start.sh /usr/local/bin/start-session-router
RUN sed -i 's/\r$//' /usr/local/bin/start-session-router && chmod 0755 /usr/local/bin/start-session-router
CMD ["start-session-router"]
