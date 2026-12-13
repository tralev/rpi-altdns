# YaCy (optional, profile "search"): a private crawler and index for overlay
# and alternative-namespace sites. Release archive from release.yacy.net,
# sha256-pinned (YaCy publishes no checksum; this is the archive's hash as
# downloaded over HTTPS on 2026-12-13). Java from Debian (YaCy needs 17+).
FROM debian:trixie-slim
ARG YACY_FILE=yacy_v1.942_202608150808_f9c4b9700.tar.gz
ARG YACY_SHA=2cb3200c951a93db8aa0ece0ea72aaeebce62385b75bff4e690793ec2c32f99f
RUN set -eu; \
    apt-get update; \
    apt-get install -y --no-install-recommends openjdk-21-jre-headless ca-certificates curl tini rsync; \
    curl -fsSL -o /tmp/yacy.tgz "https://release.yacy.net/${YACY_FILE}"; \
    echo "${YACY_SHA}  /tmp/yacy.tgz" | sha256sum -c -; \
    tar xzf /tmp/yacy.tgz -C /opt; \
    rm -rf /tmp/yacy.tgz /opt/yacy/addon /var/lib/apt/lists/*; \
    useradd -r -u 10027 -d /store -s /usr/sbin/nologin yacy; \
    install -d -o yacy -g yacy -m 0750 /store /ram
COPY --chmod=755 start.sh /usr/local/bin/start-yacy
USER yacy
EXPOSE 8090
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/start-yacy"]
