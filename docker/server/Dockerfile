# Debian, not Alpine: the search model runs on ONNX Runtime, which needs glibc.
FROM node:22-slim AS build

WORKDIR /app
# Only the processor version of ONNX Runtime; the graphics card one is huge.
ENV ONNXRUNTIME_NODE_INSTALL_CUDA=skip

COPY package.json package-lock.json ./
COPY client/package.json client/package.json
COPY server/package.json server/package.json
# The cache keeps finished downloads, so a build cut off by a bad connection goes on
# where it stopped.
RUN --mount=type=cache,id=muse-npm,target=/root/.npm \
    npm config set fetch-retries 5 && \
    npm config set fetch-retry-mintimeout 20000 && \
    npm config set fetch-retry-maxtimeout 120000 && \
    npm ci --prefer-offline -w server

COPY server server
RUN npm run build -w server
# npm puts a package here instead of the root when versions differ.
# The search model goes into the image, so Muse never downloads it while running.
# A copy in server/.models is used if it is the right one.
# ONNX Runtime comes with files for browsers, Windows, Mac and the other processor.
RUN npm prune --omit=dev -w server && mkdir -p server/node_modules && \
    node server/dist/scripts/fetch-model.js && \
    cd node_modules && rm -rf onnxruntime-web/dist && \
    find onnxruntime-node/bin -mindepth 3 -maxdepth 3 ! -path "*/linux/$(node -p process.arch)" -exec rm -rf {} +

FROM node:22-slim

WORKDIR /app
ENV NODE_ENV=production

COPY package.json package-lock.json ./
COPY client/package.json client/package.json
COPY server/package.json server/package.json
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/server/node_modules ./server/node_modules
COPY --from=build /app/server/dist server/dist
COPY --from=build /app/server/.models server/.models

EXPOSE 3002
CMD ["node", "server/dist/index.js"]
