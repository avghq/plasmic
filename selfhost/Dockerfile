# syntax=docker/dockerfile:1
#
# Production-style single image for self-hosting Plasmic Studio (avghq fork).
# Build context: the repository root.  Example:
#   docker build -f selfhost/Dockerfile --build-context selfhost=./selfhost \
#     --build-arg PUBLIC_URL=https://plasmic.example.com \
#     --build-arg HOST_URL=https://plasmic-host.example.com .
#
# Upstream only documents a dev stack (docker-compose.yml, `pnpm dev`). This image
# follows the same setup steps as platform/wab/tools/docker-dev/Dockerfile.dev.aio
# but then builds the Studio frontend for production (`rsbuild build`) so the
# backend (port 3004) serves it from platform/wab/build. No file watchers.
#
# The public URLs are baked into the frontend bundle at build time.

FROM node:24.22.1-alpine AS builder

ARG PUBLIC_URL=https://plasmic.avghq.com
ARG HOST_URL=https://plasmic-host.avghq.com

ENV PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 \
    CI=1

RUN apk add --no-cache bash git curl wget python3 py3-pip postgresql-client build-base make
RUN corepack enable pnpm

WORKDIR /plasmic
COPY . .
# rsbuild names files after `git rev-parse HEAD`. The build context leaves .git out so
# that unrelated commits (for example to selfhost/) do not invalidate the build cache.
RUN git init -q && git -c user.email=build@localhost -c user.name=build commit -q --allow-empty -m build

# Same as the upstream dev image: build secrets are placeholders only used at build
# time; they are NOT copied into the runtime image.
RUN mkdir -p /tmp/.plasmic \
 && cp platform/wab/tools/docker-dev/secrets.json /tmp/.plasmic/secrets.json \
 && pnpm setup \
 && pnpm build:canvas-packages

# Studio frontend (production bundle), with the public URLs baked in.
# The production build insists on non-empty telemetry variables; they are placeholders
# that point nowhere, so nothing is sent to Plasmic's analytics, error tracking or Stripe.
WORKDIR /plasmic/platform/wab
RUN pnpm build-css \
 && NODE_ENV=production \
    NODE_OPTIONS=--max-old-space-size=10240 \
    POSTHOG_API_KEY=unused \
    POSTHOG_HOST=http://127.0.0.1:1 \
    POSTHOG_REVERSE_PROXY_HOST=http://127.0.0.1:1 \
    SENTRY_DSN=http://unused@127.0.0.1:1/1 \
    SENTRY_ORG_ID=0 \
    SENTRY_PROJECT_ID=0 \
    STRIPE_PUBLISHABLE_KEY=unused \
    PUBLIC_URL=${PUBLIC_URL} \
    STATIC_URL=${PUBLIC_URL} \
    REACT_APP_PUBLIC_URL=${PUBLIC_URL} \
    REACT_APP_DEFAULT_HOST_URL=${HOST_URL}/static/host.html \
    pnpm rsbuild build

# --- Runtime ---
FROM node:24.22.1-alpine

RUN apk add --no-cache bash git jq postgresql-client make python3 build-base \
 && addgroup -S plasmic && adduser -S plasmic -G plasmic

COPY --chown=plasmic:plasmic --from=builder /plasmic /plasmic
# `selfhost` is a named build context (see the workflow), kept out of the main context.
COPY --from=selfhost entrypoint.sh /usr/local/bin/plasmic-entrypoint
COPY --from=selfhost serve-static.patch /tmp/serve-static.patch
RUN chmod +x /usr/local/bin/plasmic-entrypoint \
 && cd /plasmic && git apply /tmp/serve-static.patch && rm /tmp/serve-static.patch

USER plasmic
WORKDIR /plasmic/platform/wab

ENV NODE_ENV=production \
    SERVE_STATIC=1
EXPOSE 3004
ENTRYPOINT ["/usr/local/bin/plasmic-entrypoint"]
