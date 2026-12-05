FROM node:24-alpine AS build
WORKDIR /app
COPY --chmod=0644 package.json package-lock.json ./
RUN npm ci
COPY prisma prisma
COPY --chmod=0644 prisma.config.ts tsconfig.json ./
COPY src src
RUN DATABASE_URL=postgresql://build:build@127.0.0.1/build npm run build

FROM build AS migration
RUN chmod -R a+rX prisma src && printf 'production\n' > /app/.index-runtime && chmod 0444 /app/.index-runtime
USER node
ENV NODE_ENV=production INDEX_CONTAINER=1
ENTRYPOINT ["sh", "-ec", "export DATABASE_URL=\"$(cat /run/secrets/database_url)\"; exec node node_modules/prisma/build/index.js migrate deploy"]

FROM build AS dependencies
RUN npm prune --omit=dev

FROM node:24-alpine AS runtime-files
WORKDIR /app
COPY --from=dependencies /app/node_modules node_modules
COPY --from=build /app/dist dist
EXPOSE 3000
ENTRYPOINT ["sh", "-ec", "export DATABASE_URL=\"$(cat /run/secrets/database_url)\"; exec node dist/main.js"]

FROM runtime-files AS functional-runtime
RUN printf 'functional\n' > /app/.index-runtime && chmod 0444 /app/.index-runtime
ENV NODE_ENV=test INDEX_CONTAINER=1 INDEX_FUNCTIONAL_TEST=1
COPY --chmod=0444 deploy/seed-functional.cjs /app/seed-functional.cjs
USER node

FROM runtime-files AS runtime
RUN printf 'production\n' > /app/.index-runtime && chmod 0444 /app/.index-runtime
ENV NODE_ENV=production INDEX_CONTAINER=1
USER node
