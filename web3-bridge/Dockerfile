FROM debian:trixie-slim
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3 python3-dnslib python3-pycryptodome ca-certificates bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10012 --no-create-home bridge
COPY --chmod=644 bridge.py /app/bridge.py
RUN sed -i 's/\r$//' /app/bridge.py && python3 -m py_compile /app/bridge.py
USER bridge
EXPOSE 53/udp 53/tcp 8080
CMD ["python3", "-u", "/app/bridge.py", "serve"]
