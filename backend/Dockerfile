FROM node:24-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY prisma prisma
COPY prisma.config.ts tsconfig.json ./
COPY src src
RUN DATABASE_URL=postgresql://build:build@127.0.0.1/build npm run build

FROM build AS migration
USER node
ENV NODE_ENV=production INDEX_CONTAINER=1
ENTRYPOINT ["sh", "-ec", "export DATABASE_URL=\"$(cat /run/secrets/database_url)\"; exec npm run db:migrate"]

FROM build AS dependencies
RUN npm prune --omit=dev

FROM node:24-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production INDEX_CONTAINER=1
COPY --from=dependencies /app/node_modules node_modules
COPY --from=build /app/dist dist
USER node
EXPOSE 3000
ENTRYPOINT ["sh", "-ec", "export DATABASE_URL=\"$(cat /run/secrets/database_url)\"; exec node dist/main.js"]
