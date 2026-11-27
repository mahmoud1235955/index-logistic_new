# Index Logistics B1

Local NestJS modular monolith with Health, Identity, Taxonomy, and Directory modules. The B3 migration seeds CAT-01–CAT-35 and SEC-01–SEC-08. The directory starts without companies, trade evidence, countries, products, or HS records.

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

Run `npm test` in `backend/` after building and applying migrations with PostgreSQL and Mailpit running. The integration tests use local API ports 3102–3104 and disposable records.

Public browsing uses `/api/v1/catalog` and `/api/v1/directory`. Organization owners and admins manage drafts under `/api/v1/organizations/{id}/directory`. In the local database, a trusted operator can set `User.directoryReviewer` for an existing verified account. That role manages reference records and reviews company revisions under `/api/v1/directory/reference` and `/api/v1/directory/review`. Use public-safe provenance labels and review references. Private source references and trade evidence stay out of the public API.

Company data import is available under the Flutter administration menu. Use UTF-8 CSV or one-sheet XLSX with a header row, up to 1 MiB and 200 data rows. Map Arabic and English company names and activities and a country from the directory reference records. Format contact and registration identifiers as text in Excel. Applying creates private drafts. A different reviewer can publish a batch if its license permits publication. Applying or rolling back clears the staged cells. Import tests also use local port 3106.
