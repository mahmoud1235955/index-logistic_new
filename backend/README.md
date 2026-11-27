# Index Logistics B1

Local NestJS modular monolith with Health and Taxonomy modules. Taxonomy reads published categories from PostgreSQL through Prisma. The initial schema is empty. Flutter continues to use its existing local catalog.

Use Node.js 22.12+ or 24 and a running Docker Engine with Compose. From `backend/`, copy `.env.example` to `.env`. Set `POSTGRES_PASSWORD` to a unique local password (hex is convenient) and set `DATABASE_URL` in the form `postgresql://index_logistics:<url-encoded-password>@127.0.0.1:5432/index_logistics`. Keep `.env` out of Git.

```sh
npm ci
docker compose up -d --wait
npm run db:migrate
npm run db:status
npm run build
npm start
```

- Live check at http://127.0.0.1:3000/api/v1/health/live
- Database and schema readiness at http://127.0.0.1:3000/api/v1/health/ready
- Published categories at http://127.0.0.1:3000/api/v1/catalog/categories with optional `limit` and `after` query parameters and Arabic or English via `Accept-Language`
- Development Swagger at http://127.0.0.1:3000/docs

`docker compose down` stops the database and retains the named volume. The API and PostgreSQL bind to IPv4 loopback. Browser cross-origin access is disabled by default.
