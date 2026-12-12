# syntax=docker/dockerfile:1
FROM alpine:3.25

# Paketversionen bewusst nicht gepinnt: Alpine entfernt alte Versionen aus dem Repo.
# hadolint ignore=DL3018
RUN apk add --no-cache ca-certificates curl jq python3 tzdata \
 && addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app \
 && install -d -o app -g app /state

WORKDIR /app
COPY --chmod=0755 hetzner-ddns.sh start.sh ./

USER 10001:10001
VOLUME ["/state"]
EXPOSE 22222

HEALTHCHECK --interval=60s --timeout=5s --start-period=30s --retries=3 \
  CMD ["/bin/sh", "-c", "curl -fsS http://127.0.0.1:22222/healthz | grep -qx OK"]

ENTRYPOINT ["/app/start.sh"]
