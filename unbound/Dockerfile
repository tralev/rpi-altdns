FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      unbound ca-certificates bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*
COPY --chmod=644 unbound.conf /etc/unbound/unbound.conf
COPY --chmod=755 make-opennic.sh /usr/local/sbin/make-opennic.sh
RUN sed -i 's/\r$//' /usr/local/sbin/make-opennic.sh && sh /usr/local/sbin/make-opennic.sh \
 && unbound-checkconf /etc/unbound/unbound.conf
EXPOSE 53/udp 53/tcp
# -d: stay in foreground, -p: no pidfile
CMD ["unbound", "-d", "-p", "-c", "/etc/unbound/unbound.conf"]
