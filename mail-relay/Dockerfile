# W4H mail relay. Runs on a W4H-team host behind HTTPS (for example Cloud Run, or a
# server with a TLS proxy). Holds the Gmail app password; pilot installs never do.
FROM node:22-slim
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev --no-audit --no-fund && npm cache clean --force
COPY relay.mjs tokens.mjs ./
RUN mkdir -p /data && chown node:node /data
USER node
ENV RELAY_PORT=8080 RELAY_TOKENS_FILE=/data/tokens.json
VOLUME /data
EXPOSE 8080
HEALTHCHECK CMD node -e "fetch('http://127.0.0.1:'+(process.env.RELAY_PORT||8080)+'/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "relay.mjs"]
