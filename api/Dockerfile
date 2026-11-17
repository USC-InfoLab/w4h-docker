# Built with: docker compose build api  (context: ../w4h-api, additional contexts docs + deploy)
FROM node:22

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC
# Fixed, user-independent cache dir: install runs as root, the app runs as the
# unprivileged w4h user below, and Playwright's default cache path is under
# whichever user's home is active, so it must not be tied to either one.
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

WORKDIR /app

# gosu drops from root to the unprivileged w4h user after the entrypoint fixes
# bind-mount ownership on /app/persist (see container-entrypoint.sh) — the
# ./data host directory belongs to whoever cloned the repo (or to root if Docker
# created it), which almost never matches the uid of the w4h system user inside the image,
# so a bind mount there needs a runtime chown, not just a build-time one.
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
# resolved by DOCS_REPO_PATH=../w4h-docs (default in .env.example) relative to /app.
COPY --from=docs . /w4h-docs

RUN groupadd --system w4h && useradd --system --gid w4h --home /app w4h \
  && mkdir -p /app/persist \
  && chown -R w4h:w4h /app \
  && chmod +x /container-entrypoint.sh

# Declared last: an ENV that changes with every commit would invalidate every layer after it,
# including the slow npm ci and playwright install above.
ARG GIT_COMMIT=unknown
ENV GIT_COMMIT=${GIT_COMMIT}

EXPOSE 2026

ENTRYPOINT ["/container-entrypoint.sh"]
