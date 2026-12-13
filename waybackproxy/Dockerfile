# WaybackProxy: the web as the Internet Archive saved it on a chosen date.
FROM debian:trixie-slim
ARG WBP_COMMIT=b2aae73829b647d7cd09875af6e35ee20e9e9269
ARG WBP_SHA=ee92fcbfcb3bb80967953e4794ceac6bb9375214ad3a4d216075e63644cd2ee9
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl tini python3 python3-urllib3 \
 && curl -fsSL -o /tmp/wbp.tgz https://github.com/richardg867/WaybackProxy/archive/${WBP_COMMIT}.tar.gz \
 && echo "${WBP_SHA}  /tmp/wbp.tgz" | sha256sum -c - \
 && mkdir /app && tar xzf /tmp/wbp.tgz -C /app --strip-components=1 \
 && apt-get purge -y curl && apt-get autoremove -y \
 && rm -rf /var/lib/apt/lists/* /tmp/wbp.tgz \
 && useradd -r -u 10043 -d /app -s /usr/sbin/nologin wbp \
 && chown wbp:wbp /app/config.json
COPY --chmod=644 start.sh /start.sh
USER wbp
WORKDIR /app
EXPOSE 8183
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["sh", "/start.sh"]
