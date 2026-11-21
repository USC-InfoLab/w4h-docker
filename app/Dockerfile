# Built with: docker compose -f docker-compose.yml -f docker-compose.build.yml build app  (context: ../w4h-app, additional context deploy)
FROM node:22 AS builder

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY index.html jsconfig.json vite.config.js ./
COPY public ./public
COPY src ./src

# public/docs-media is a dev-only symlink to ../w4h-docs/media, outside this
# build context — dangling here. Production serves /docs-media/ from the api
# (see nginx.conf), so it isn't needed in the built image.
RUN rm -f ./public/docs-media

ENV VITE_API_URL=/api/
ARG VITE_JUPYTER_URL=http://127.0.0.1:8888
ENV VITE_JUPYTER_URL=${VITE_JUPYTER_URL}
# Version label in the app (src/utils/release.js); empty falls back to package.json.
ARG VITE_VERSION=
ARG VITE_GIT_HASH=
ENV VITE_VERSION=${VITE_VERSION} VITE_GIT_HASH=${VITE_GIT_HASH}
RUN npm run build

FROM nginx:alpine

COPY --from=builder /app/dist /usr/share/nginx/html
COPY --from=deploy nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80
