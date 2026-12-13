# Browservice: a Chromium (CEF) browser on this machine, shown to old browsers
# as images. Official AppImage (sha256-pinned), unpacked at build time.
FROM debian:trixie-slim AS fetch
ARG TARGETARCH
ARG BS_VER=0.9.12.2
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl
WORKDIR /x
RUN set -eu; \
    case "$TARGETARCH" in \
      arm64) A=aarch64; S=c09ffb2b2b95f18bda8fd471ff3e6a1a768faf1cf03d3809dabd18e5bb35f504 ;; \
      amd64) A=x86_64;  S=967d3e68d48fbf58121529dc5bc67ecff0a1cb767836414d8a7344ba048cbd51 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o bs.AppImage \
      "https://github.com/ttalvitie/browservice/releases/download/v${BS_VER}/browservice-v${BS_VER}-${A}.AppImage"; \
    echo "${S}  bs.AppImage" | sha256sum -c -; \
    chmod +x bs.AppImage; ./bs.AppImage --appimage-extract >/dev/null; \
    mv squashfs-root /opt/browservice; rm bs.AppImage

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends tini \
 && rm -rf /var/lib/apt/lists/* \
 && useradd -r -u 10042 -m -d /home/browservice -s /usr/sbin/nologin browservice
COPY --from=fetch /opt/browservice /opt/browservice
USER browservice
EXPOSE 8182
ENTRYPOINT ["/usr/bin/tini", "--"]
# compose.yaml sets the full command (start page = FrogFind on LOCAL_DOMAIN).
# Incognito (no --data-dir): nothing is written to disk.
CMD ["/opt/browservice/AppRun", \
     "--vice-opt-http-listen-addr=0.0.0.0:8182", \
     "--chromium-args=no-sandbox", \
     "--window-limit=4"]
