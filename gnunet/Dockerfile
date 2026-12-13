# GNUnet built from the signed GNU release. Debian trixie only has 0.20,
# which can no longer talk to the live network (0.29, Aug 2026; every
# major release since 0.21 broke compatibility with the previous one).
FROM debian:trixie-slim AS build
ARG GNUNET_VERSION=0.29.0
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl gpgv xz-utils build-essential meson ninja-build pkg-config \
      libgcrypt20-dev libsodium-dev libunistring-dev libidn2-dev libgnutls28-dev \
      libcurl4-gnutls-dev libmicrohttpd-dev libsqlite3-dev libjansson-dev zlib1g-dev \
      libltdl-dev libextractor-dev libjose-dev libssl-dev gettext python3 \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
RUN set -eu; \
    curl -fsSLO "https://ftp.gnu.org/gnu/gnunet/gnunet-${GNUNET_VERSION}.tar.gz"; \
    curl -fsSLO "https://ftp.gnu.org/gnu/gnunet/gnunet-${GNUNET_VERSION}.tar.gz.sig"; \
    curl -fsSLo gnu-keyring.gpg https://ftp.gnu.org/gnu/gnu-keyring.gpg; \
    gpgv --keyring ./gnu-keyring.gpg "gnunet-${GNUNET_VERSION}.tar.gz.sig" "gnunet-${GNUNET_VERSION}.tar.gz"; \
    tar xzf "gnunet-${GNUNET_VERSION}.tar.gz"
RUN cd "gnunet-${GNUNET_VERSION}" \
 && meson setup build --prefix=/opt/gnunet --buildtype=release \
 && meson compile -C build \
 && meson install -C build

FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates libgcrypt20 libsodium23 libunistring5 libidn2-0 libgnutls30t64 \
      libcurl3t64-gnutls libmicrohttpd12t64 libsqlite3-0 libjansson4 zlib1g libltdl7 \
      libextractor3 libjose0 libssl3t64 bind9-dnsutils iproute2 \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10024 --create-home --home-dir /data gnunet
COPY --from=build /opt/gnunet /opt/gnunet
# meson puts libraries in lib/<multiarch> (aarch64 or x86_64)
ENV PATH=/opt/gnunet/bin:$PATH LD_LIBRARY_PATH=/opt/gnunet/lib:/opt/gnunet/lib/aarch64-linux-gnu:/opt/gnunet/lib/x86_64-linux-gnu
COPY start.sh /usr/local/bin/start-gnunet
RUN sed -i 's/\r$//' /usr/local/bin/start-gnunet && chmod 0755 /usr/local/bin/start-gnunet \
 && gnunet-arm -v
USER gnunet
WORKDIR /data
CMD ["start-gnunet"]
