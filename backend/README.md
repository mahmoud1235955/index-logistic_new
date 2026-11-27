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

`docker compose down` stops the services and retains the database volume. All services bind to IPv4 loopback.

## Local accounts

Use test email addresses and retrieve verification and reset codes from [Mailpit](http://127.0.0.1:8025). The API saves messages through Mailpit’s loopback send endpoint. Each code is single-use. The development browser origin defaults to `http://127.0.0.1:8765`.

From the Flutter root, run `flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8765`. The app uses the local API on port 3000 by default. Set `--dart-define=INDEX_API_URL=http://127.0.0.1:3000/api/v1/` to override the development address. Flutter keeps session tokens in memory for the current run.

Run `npm test` in `backend/` after building and applying migrations with PostgreSQL and Mailpit running. The integration test uses local API ports 3102–3103 and disposable test accounts.
