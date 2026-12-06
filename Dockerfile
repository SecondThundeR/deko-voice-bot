FROM node:26.14.0-slim AS tooling
WORKDIR /usr/src/app

RUN npm install -g pnpm@12.26.0

FROM tooling AS build
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile
COPY . .
RUN pnpm build

FROM tooling AS prod-deps
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --prod --frozen-lockfile

FROM debian:trixie-slim AS release
WORKDIR /usr/src/app

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    && mkdir -p /usr/share/keyrings \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
    | gpg --dearmor -o /usr/share/keyrings/postgres.gpg \
    && . /etc/os-release \
    && echo "deb [signed-by=/usr/share/keyrings/postgres.gpg] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
    > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends libatomic1 libstdc++6 postgresql-client-18 \
    && apt-get purge -y --auto-remove curl gnupg \
    && rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production
COPY --from=tooling /usr/local/bin/node /usr/local/bin/docker-entrypoint.sh /usr/local/bin/
COPY --from=mwader/static-ffmpeg:8.1.2 /ffmpeg /usr/local/bin/
RUN groupadd --gid 1000 node \
    && useradd --uid 1000 --gid node --shell /bin/bash --create-home node
COPY --from=prod-deps --chown=node:node /usr/src/app/node_modules node_modules
COPY --from=build --chown=node:node /usr/src/app/src/environment.ts src/environment.ts
COPY --from=build --chown=node:node /usr/src/app/dist dist
COPY --from=build --chown=node:node /usr/src/app/drizzle drizzle
COPY --from=build --chown=node:node /usr/src/app/locales locales
COPY --from=build --chown=node:node /usr/src/app/package.json ./
RUN chown node:node /usr/src/app

USER node
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["node", "--enable-source-maps", "./dist/main.mjs"]
