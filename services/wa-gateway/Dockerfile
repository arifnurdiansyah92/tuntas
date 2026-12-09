# Tuntas WhatsApp (Scan QR) gateway. Pure Go (no CGO).
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY *.go ./
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/wa-gateway .

FROM alpine:3.21
# ca-certificates: TLS to WhatsApp; tzdata: log timestamps; busybox wget (in the base image) serves the healthcheck.
RUN apk add --no-cache ca-certificates tzdata \
 && adduser -D -H -u 10001 wagateway
COPY --from=build /out/wa-gateway /usr/local/bin/wa-gateway
USER wagateway
ENV PORT=8090
EXPOSE 8090
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8090/healthz || exit 1
ENTRYPOINT ["/usr/local/bin/wa-gateway"]
