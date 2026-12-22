# syntax=docker/dockerfile:1
#
# Excalidraw web app, rebuilt from upstream source.
#
# Build context: a checkout of excalidraw/excalidraw at the pinned commit
#   (upstream's own .dockerignore applies).
# Named context "config": this repository's image/ directory
#   (docker buildx build --build-context config=image ...).
#
# The build stage is upstream's Dockerfile (release branch) unchanged apart
# from the explicit registry prefix and a step that drops the source maps.
# It runs once on the build platform because the output is static files, so
# arm64 costs no emulation.

# Runtime base image, declared once for both the runtime FROM and its
# base-image label. Renovate expands ARG values used in FROM and updates this
# line, so the label can't go stale.
ARG RUNTIME_IMAGE=dhi.io/nginx:1.30.9-alpine3.23@sha256:6b798b21e84386898f1996d90b133c9db5bb09b603ee4eb2d7119093e9bf953f

FROM --platform=${BUILDPLATFORM} docker.io/library/node:24@sha256:8530f76a96d88820d288761f022e318970dda93d01536919fbc16076b7983e63 AS build

WORKDIR /opt/node_app

# pnpm is provided by corepack, at the version pinned by "packageManager" in
# package.json
ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable

COPY . .

# Upstream references TARGETARCH without declaring it, so it is empty here as
# in upstream's own image; the build output does not depend on it.
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    npm_config_target_arch=${TARGETARCH} pnpm install --frozen-lockfile \
    --store-dir /pnpm/store --package-import-method copy \
    --config.fetch-timeout=600000

ARG NODE_ENV=production

RUN npm_config_target_arch=${TARGETARCH} pnpm build:app:docker

# Not in upstream's Dockerfile: drop the source maps, about 45% of the build
# output (17.4 of 38.9 MB on 2026-12-21). Browsers only fetch them with dev
# tools open, and the service worker does not precache any.
RUN find excalidraw-app/build -type f -name '*.map' -delete

# Runtime: Docker Hardened Image nginx, stable line on Alpine (upstream uses
# nginx:stable-alpine-slim). Runs as UID 65532 and has no package manager, but
# ships busybox (sh, wget). alpine3.23, not 3.24: Trivy 0.77.0 detects no OS
# in the 3.24 variant, so the scan gate would pass without checking anything.
FROM ${RUNTIME_IMAGE}

ARG RUNTIME_IMAGE

ARG EXCALIDRAW_REVISION=unknown
ARG VERSION=dev

LABEL org.opencontainers.image.title="Excalidraw" \
      org.opencontainers.image.description="Excalidraw web app built from upstream source on a Docker Hardened nginx runtime" \
      org.opencontainers.image.source="https://github.com/DevSecNinja/excalidraw-image" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.licenses="MIT AND Apache-2.0 AND BSD-2-Clause" \
      org.opencontainers.image.base.name="${RUNTIME_IMAGE}" \
      io.github.devsecninja.upstream.source="https://github.com/excalidraw/excalidraw" \
      io.github.devsecninja.upstream.revision="${EXCALIDRAW_REVISION}"

COPY --from=config nginx.conf /etc/nginx/nginx.conf
COPY --from=build /opt/node_app/excalidraw-app/build /usr/share/nginx/html

EXPOSE 8080

# Same probe as upstream's image, with busybox wget.
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
    CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/"]
