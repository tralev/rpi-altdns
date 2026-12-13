# FrogFind: text-only search (DuckDuckGo HTML) + reader view, for old browsers.
FROM debian:trixie-slim AS build
ARG FF_COMMIT=d70edb9f2e6c098db3f44943cd671ddcf3088ff9
ARG FF_SHA=f0ba283714c4ca69c03efa6b7f5819cdfd8bc1669ec0d10c0fa8cb73878bc4a3
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl composer php-cli php-xml php-mbstring unzip
WORKDIR /app
RUN curl -fsSL -o /tmp/ff.tgz https://github.com/ActionRetro/FrogFind/archive/${FF_COMMIT}.tar.gz \
 && echo "${FF_SHA}  /tmp/ff.tgz" | sha256sum -c - \
 && tar xzf /tmp/ff.tgz --strip-components=1 \
 && rm -f .DS_Store \
 && composer install --no-dev --no-interaction --no-progress --prefer-dist

FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates tini php-cli php-xml php-mbstring php-gd \
 && rm -rf /var/lib/apt/lists/* \
 && useradd -r -u 10044 -d /app -s /usr/sbin/nologin frogfind
COPY --from=build /app /app
USER frogfind
WORKDIR /app
ENV PHP_CLI_SERVER_WORKERS=4
EXPOSE 8080
ENTRYPOINT ["/usr/bin/tini", "--"]
# Some sites (e.g. Wikipedia) refuse requests that carry no User-Agent.
CMD ["php", "-d", "display_errors=0", "-d", "user_agent=\"Mozilla/5.0 (compatible; FrogFind self-hosted)\"", \
     "-S", "0.0.0.0:8080", "-t", "/app"]
