FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends openssl \
 && rm -rf /var/lib/apt/lists/*
COPY make-ca.sh /usr/local/bin/make-ca.sh
RUN chmod 755 /usr/local/bin/make-ca.sh
CMD ["/usr/local/bin/make-ca.sh"]
