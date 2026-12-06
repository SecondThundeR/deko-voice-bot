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

FROM debian:trixie-slim AS ffmpeg-build
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential ca-certificates curl libopus-dev nasm pkg-config xz-utils

WORKDIR /usr/src/ffmpeg
# Keep the native build limited to the bot's local MP3-to-Ogg/Opus path.
RUN curl -fsSLo /tmp/ffmpeg.tar.xz https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz \
    && echo '8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac  /tmp/ffmpeg.tar.xz' | sha256sum -c - \
    && tar -xJf /tmp/ffmpeg.tar.xz --strip-components=1 \
    && ./configure --disable-everything --disable-autodetect --disable-network \
        --disable-doc --disable-ffplay --disable-ffprobe --disable-avdevice \
        --enable-libopus --enable-demuxer=mp3 --enable-decoder=mp3,mp3float \
        --enable-parser=mpegaudio --enable-encoder=libopus --enable-muxer=ogg \
        --enable-protocol=file --enable-filter=aresample \
    && make -j"$(nproc)" ffmpeg \
    && strip ffmpeg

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
    && apt-get install -y --no-install-recommends libatomic1 libstdc++6 libopus0 libpq5 liblz4-1 libzstd1 zlib1g \
    && client_dir="$(mktemp -d)" \
    && chmod 755 "$client_dir" \
    && (cd "$client_dir" && apt-get download postgresql-client-18) \
    && dpkg-deb --extract "$client_dir"/postgresql-client-18_*.deb "$client_dir/extracted" \
    && install -m 755 "$client_dir"/extracted/usr/lib/postgresql/18/bin/pg_dump \
        "$client_dir"/extracted/usr/lib/postgresql/18/bin/pg_restore /usr/local/bin/ \
    && mkdir -p /usr/share/doc/postgresql-client-18 \
    && install -m 644 "$client_dir"/extracted/usr/share/doc/postgresql-client-18/copyright \
        /usr/share/doc/postgresql-client-18/ \
    && rm -rf "$client_dir" \
    && apt-get purge -y --auto-remove curl gnupg \
    && rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production
COPY --from=tooling /usr/local/bin/node /usr/local/bin/docker-entrypoint.sh /usr/local/bin/
COPY --from=ffmpeg-build /usr/src/ffmpeg/ffmpeg /usr/local/bin/
COPY --from=ffmpeg-build /usr/src/ffmpeg/COPYING.LGPLv2.1 /usr/src/ffmpeg/LICENSE.md /usr/share/doc/ffmpeg/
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
