# Build context: a checkout of github.com/liapkin/wallet-budget
# Two images from one file: --target api and --target web
# "packaging" is a second build context: this folder

FROM docker.io/library/node:24-alpine AS deps
WORKDIR /src
RUN npm install -g pnpm@11.15.1
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY shared/package.json shared/
COPY server/package.json server/
COPY web/package.json web/
COPY cloud/package.json cloud/
RUN pnpm install --frozen-lockfile --filter server --filter web --filter shared

FROM deps AS web-build
COPY tsconfig.base.json ./
COPY shared shared
COPY config/seed-config.example.json config/
COPY web web
RUN pnpm --filter web exec ng build

FROM docker.io/library/node:24-alpine AS api-deps
WORKDIR /src
RUN npm install -g pnpm@11.15.1
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY shared/package.json shared/
COPY server/package.json server/
COPY web/package.json web/
COPY cloud/package.json cloud/
RUN pnpm install --frozen-lockfile --prod --filter server --filter shared

FROM docker.io/library/node:24-alpine AS api
ENV NODE_ENV=production DEMO=1 PORT=3000
WORKDIR /app
# npm is not needed at run time, and removing it removes its vulnerabilities too
RUN apk upgrade --no-cache && apk add --no-cache tini && rm -rf /usr/local/lib/node_modules /usr/local/bin/npm /usr/local/bin/npx /opt/yarn* /usr/local/bin/yarn*
COPY --from=api-deps /src/node_modules node_modules
COPY --from=api-deps /src/server/node_modules server/node_modules
COPY package.json ./
COPY config/seed-config.example.json config/
COPY shared shared
COPY server server
RUN mkdir data && chown 1000:1000 data
USER 1000:1000
WORKDIR /app/server
# The main process of a container ignores the stop signal unless it handles it, and
# the app does not. tini takes that place and passes the signal on.
ENTRYPOINT ["tini", "--"]
CMD ["node", "src/main.ts"]

FROM docker.io/library/nginx:stable-alpine-slim AS web
RUN apk upgrade --no-cache
COPY --from=packaging nginx.conf /etc/nginx/nginx.conf
COPY --from=web-build /src/web/dist/web/browser /usr/share/nginx/html
USER 101:101
CMD ["nginx", "-g", "daemon off;"]
ENTRYPOINT []
