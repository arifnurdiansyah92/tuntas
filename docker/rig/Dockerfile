# Local verification rig: the Ruby + Node toolchain the CI workflow uses
# (glibc, so the x86_64-linux precompiled gems in Gemfile.lock install without
# compiling). Gems and node_modules live in named volumes, the source is
# bind-mounted — see docker/rig/compose.yaml and docs/local-rig.md.
FROM node:24.13.0-bookworm-slim AS node

FROM ruby:3.4.4-bookworm

RUN apt-get update \
  && apt-get install -y --no-install-recommends postgresql-client libpq-dev libvips42 imagemagick \
  && rm -rf /var/lib/apt/lists/*

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
  && npm install -g pnpm@10.2.0 \
  && gem install bundler -v 2.5.16 \
  && git config --system --add safe.directory '*'

ENV BUNDLE_PATH=/bundle \
  BUNDLE_JOBS=8 \
  TZ=UTC

WORKDIR /app
