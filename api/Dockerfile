# Built with: docker compose -f docker-compose.yml -f docker-compose.build.yml build api  (context: ../w4h-api, additional contexts docs + deploy)
FROM node:22

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC
# Fixed, user-independent cache dir: install runs as root, and the app runs as
# whichever uid owns ./data (or w4h), so it must not live under any user's home;
# the o+rX below makes it readable to an arbitrary uid.
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

WORKDIR /app

# gosu lets container-entrypoint.sh drop from root to the uid:gid that owns
# /app/persist (the host's ./data), or to w4h when ./data is root-owned.
# Installed before any COPY so source or lockfile changes never re-run it.
RUN apt-get update && apt-get install -y --no-install-recommends gosu \
  && rm -rf /var/lib/apt/lists/*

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
COPY --from=deploy container-entrypoint.sh /container-entrypoint.sh

# Docs markdown baked in at build time from the sibling w4h-docs checkout,
# found via DOCS_REPO_PATH, which docker-compose.yml sets to /w4h-docs.
COPY --from=docs . /w4h-docs

RUN groupadd --system w4h && useradd --system --gid w4h --home /app w4h \
  && mkdir -p /app/persist \
  && chown -R w4h:w4h /app \
  && chmod +x /container-entrypoint.sh

# This image has no Python: in-app Run of importers answers with a pointer to the Jupyter
# notebooks instead of failing on a clone or a missing run.sh. In the image, not in compose,
# so an images-only Update carries it.
ENV CONTRIBUTION_RUNNER_NO_PYTHON=1

# Declared last: an ENV that changes with every commit would invalidate every layer after it,
# including the slow npm ci and playwright install above.
ARG GIT_COMMIT=unknown
ENV GIT_COMMIT=${GIT_COMMIT}

EXPOSE 2026

ENTRYPOINT ["/container-entrypoint.sh"]
