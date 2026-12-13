# hnsd: Handshake light resolver. Keeps only block headers, in RAM.
FROM debian:trixie-slim AS build
ARG HNSD_REF=0cb70e565b1b659bf85484e1a445825be306fda1
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      git ca-certificates build-essential automake autoconf libtool pkg-config \
      libunbound-dev libuv1-dev \
 && rm -rf /var/lib/apt/lists/*
RUN git clone https://github.com/handshake-org/hnsd /src \
 && cd /src && git checkout "$HNSD_REF" \
 && ./autogen.sh && ./configure && make -j4 \
 && install -m 0755 hnsd /usr/local/bin/hnsd

FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      libunbound8 ca-certificates bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10011 --no-create-home hnsd
COPY --from=build /usr/local/bin/hnsd /usr/local/bin/hnsd
USER hnsd
EXPOSE 53/udp 53/tcp
# -t: start syncing from the built-in checkpoint (minutes, not hours)
# -p 4: four peers. -r: recursive resolver on port 53 for Pi-hole.
# -n: Handshake root zone, only used inside the container.
CMD ["hnsd", "-t", "-p", "4", "-r", "0.0.0.0:53", "-n", "127.0.0.1:5369"]
