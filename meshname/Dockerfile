# meshnamed: answers <name>.meshname / <name>.meship by decoding the IPv6
# address from the name itself. Built with Debian's Go.
FROM debian:trixie-slim AS build
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      golang-go git ca-certificates \
 && rm -rf /var/lib/apt/lists/*
ENV CGO_ENABLED=0 GOTOOLCHAIN=local
ARG MESHNAME_COMMIT=f928d164151a3fedb56324da5459a8daf1eea8c4
RUN git clone https://github.com/zhoreeq/meshname /src \
 && cd /src && git checkout -q "$MESHNAME_COMMIT" \
 && git log -1 --format='meshname commit %h %cd' \
 && go build -trimpath -o /meshnamed ./cmd/meshnamed

FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*
COPY --from=build /meshnamed /usr/local/bin/meshnamed
USER 10021
EXPOSE 53/udp 53/tcp
# Only .meshname (any IPv6) and .meship; ".ygg" is left to ALFIS.
CMD ["meshnamed", "-listenaddr", "0.0.0.0:53", "-networks", "meshname=::/0"]
