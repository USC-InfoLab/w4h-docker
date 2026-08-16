# Built with: docker compose build api  (context: ../w4h-api, additional contexts docs + deploy)
FROM node:22

ARG GIT_COMMIT=unknown
ENV GIT_COMMIT=${GIT_COMMIT}
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC
# Fixed, user-independent cache dir: install runs as root, the app runs as the
# unprivileged w4h user below, and Playwright's default cache path is under
# whichever user's home is active, so it must not be tied to either one.
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev \
  && npx playwright install --with-deps chromium \
  && chmod -R o+rX /ms-playwright

COPY app.js auth.js db.js ./
COPY .env.example ./
COPY bin ./bin
COPY data ./data
COPY lib ./lib
COPY routes ./routes
COPY sql ./sql

COPY --from=deploy docker-entrypoint.mjs ./docker-entrypoint.mjs

# Docs markdown baked in at build time from the sibling w4h-docs checkout,
# resolved by DOCS_REPO_PATH=../w4h-docs (default in .env.example) relative to /app.
COPY --from=docs . /w4h-docs

RUN groupadd --system w4h && useradd --system --gid w4h --home /app w4h \
  && mkdir -p /app/persist \
  && chown -R w4h:w4h /app
USER w4h

EXPOSE 2026

ENTRYPOINT ["node", "docker-entrypoint.mjs"]
