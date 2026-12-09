# syntax=docker/dockerfile:1

# ---- build stage ----
# Run the build stage natively ($BUILDPLATFORM) and cross-compile with GOARCH,
# instead of running the Go toolchain under QEMU emulation.
FROM --platform=$BUILDPLATFORM golang:1.27-alpine AS build
WORKDIR /src

# Download deps first so this layer is cached until go.mod/go.sum change.
COPY go.mod go.sum ./
RUN go mod download

COPY . .

# TARGETOS/TARGETARCH are set by buildx from --platform, so the same Dockerfile
# builds arm64 locally on a Mac and amd64 for Azure. 
# declare without defaults, to not override CI
ARG TARGETOS
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -ldflags="-s -w" -o /out/web .

# ---- runtime stage ----
# distroless/static: no shell or package manager, includes CA certs, runs as non-root.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/web /web
EXPOSE 8080 
EXPOSE 9091
USER nonroot:nonroot
ENTRYPOINT ["/web"]
