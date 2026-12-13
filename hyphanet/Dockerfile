# Hyphanet (Freenet "fred") build 1507, headless, OpenJDK from Debian.
# freenet.jar from the build01507 GitHub release; freenet-ext-29 from the
# build01506 release (identical sha256 to what 1507's dependencies.properties
# requires); the other jars from Maven Central. Every file is sha256-checked.
FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      openjdk-21-jre-headless ca-certificates curl tini unzip \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/hyphanet
RUN set -eu; \
    get() { curl -fsSL -o "$2" "$1"; echo "$3  $2" | sha256sum -c -; }; \
    GH=https://github.com/hyphanet/fred/releases/download; \
    MC=https://repo1.maven.org/maven2; \
    get $GH/build01507/freenet.jar freenet.jar 7ab7d1f36a4e0a72b72a36d9f1e1ec40f169df08b398ce26449e07621a3db60d; \
    get $GH/build01506/freenet-ext.jar freenet-ext.jar 32f2b3d6beedf54137ea2f9a3ebef67666d769f0966b08cd17fd7db59ba4d79f; \
    get $MC/org/bouncycastle/bcprov-jdk15on/1.59/bcprov-jdk15on-1.59.jar bcprov-jdk15on-1.59.jar 1c31e44e331d25e46d293b3e8ee2d07028a67db011e74cb2443285aed1d59c85; \
    get $MC/net/java/dev/jna/jna/4.5.2/jna-4.5.2.jar jna-4.5.2.jar 0c8eb7acf67261656d79005191debaba3b6bf5dd60a43735a245429381dbecff; \
    get $MC/net/java/dev/jna/jna-platform/4.5.2/jna-platform-4.5.2.jar jna-platform-4.5.2.jar f1d00c167d8921c6e23c626ef9f1c3ae0be473c95c68ffa012bc7ae55a87e2d6; \
    get $MC/io/pebbletemplates/pebble/3.1.5/pebble-3.1.5.jar pebble-3.1.5.jar d253a6dde59e138698aaaaee546461d2f1f6c8bd2aa38ecdd347df17cf90d6f0; \
    get $MC/org/unbescape/unbescape/1.1.6.RELEASE/unbescape-1.1.6.RELEASE.jar unbescape-1.1.6.RELEASE.jar 597cf87d5b1a4f385b9d1cec974b7b483abb3ee85fc5b3f8b62af8e4bec95c2c; \
    get $MC/org/slf4j/slf4j-api/1.7.25/slf4j-api-1.7.25.jar slf4j-api-1.7.25.jar 18c4a0095d5c1da6b817592e767bb23d29dd2f560ad74df75ff3961dbde25b79; \
    JI=https://raw.githubusercontent.com/hyphanet/java_installer/871466145db49a315ca28774d714458d119b3729; \
    get $JI/bin/wrapper.jar wrapper.jar 411c77d766e1592609f6d3f204d18f826005eacf85ee2d83cdd45a6e5788bb5c; \
    get $JI/offline/seednodes.fref seednodes.fref 1dc8da78a0062ae1796465c65f3b44e4277a06469c16921689fb2b7923281fff
# JNA's native library for this architecture, unpacked once here (the tmpfs
# dirs are noexec)
ARG TARGETARCH
RUN case "$TARGETARCH" in arm64) J=linux-aarch64 ;; amd64) J=linux-x86-64 ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; esac \
 && mkdir lib && unzip -j -d lib jna-4.5.2.jar "com/sun/jna/$J/libjnidispatch.so"
RUN useradd --system --uid 10026 --create-home --home-dir /data hyphanet
COPY start.sh /usr/local/bin/start-hyphanet
RUN sed -i 's/\r$//' /usr/local/bin/start-hyphanet && chmod 0755 /usr/local/bin/start-hyphanet
USER hyphanet
WORKDIR /data
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["start-hyphanet"]
