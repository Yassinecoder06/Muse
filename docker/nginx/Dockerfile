FROM node:22-slim AS client-build

WORKDIR /app

COPY package.json package-lock.json ./
COPY client/package.json client/package.json
COPY server/package.json server/package.json
# The cache keeps finished downloads, so a build cut off by a bad connection goes on
# where it stopped.
RUN --mount=type=cache,id=muse-npm,target=/root/.npm \
    npm config set fetch-retries 5 && \
    npm config set fetch-retry-mintimeout 20000 && \
    npm config set fetch-retry-maxtimeout 120000 && \
    npm ci --prefer-offline -w client

COPY client client

ARG VITE_API_URL=/api
ENV VITE_API_URL=$VITE_API_URL
RUN npm run build -w client

FROM nginx:1.27-alpine

COPY docker/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY docker/nginx/public.conf /etc/nginx/conf.d/public.conf
EXPOSE 8081
COPY --from=client-build /app/client/dist /usr/share/nginx/html
