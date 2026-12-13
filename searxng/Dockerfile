# SearXNG metasearch (optional, profile "search"). The official image, pinned
# by digest (SearXNG is not packaged in Debian). Runs as SearXNG's own user
# instead of root; settings.yml is mounted from this folder by compose.yaml,
# nothing is kept on disk.
FROM searxng/searxng:2026.12.12-24d2ed53d@sha256:2c7656ab9a5f6d50783c9345174d126c070de859ac784045b603b90db7effcd0
USER 977:977
# Docker networks here are IPv4 only
ENV GRANIAN_HOST=0.0.0.0 GRANIAN_PORT=8080 GRANIAN_WORKERS=1
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --start-interval=2s \
  CMD ["/usr/local/searxng/.venv/bin/python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/healthz', timeout=4).status == 200 else 1)"]
