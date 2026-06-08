# Nurtique

> Search-first commerce platform for industrial pump seals and HVAC controls.

A monorepo for the Nurtique catalog backend and storefront — built to deliver fast, accurate part-number search across a curated catalog of industrial replacement parts.

## Status

Day 5. Ingestion, curation, search API, and a minimal Next.js storefront are wired end-to-end. 7,234 curated products served by a 4-mode search; 309,723 staging rows held as the score-ranked backlog.

## Tech stack

- **Language:** TypeScript 5.7 (strict everywhere)
- **Runtime:** Node.js 22+
- **Package manager:** pnpm 10 workspaces
- **Database:** PostgreSQL 16 + pgbouncer (transaction pooling, SCRAM auth) + Redis 7
- **Migrations:** dbmate
- **API:** Express 5, Kysely 0.29, Zod 4, Pino, ioredis
- **Web:** Next.js 16 (App Router, RSC), React 19, Tailwind v4
- **Tooling:** Biome 2 (format + lint)
- **Search engine:** Postgres-native — `pg_trgm` for fuzzy matching, `tsvector`/`tsquery` for full-text, `citext` for case-insensitive identity columns

## Architecture

```
nurtique/
├── apps/
│   ├── agent/      Operational scripts: bulk staging import, curation runner
│   ├── api/        Express API — health + search endpoints
│   └── web/        Next.js storefront
├── packages/
│   └── shared/     Wire types — the API ↔ consumer contract
├── db/
│   ├── migrations/ dbmate migrations (initial schema + normalization functions)
│   └── seeds/      Brand seed, auto-derived from staging
├── infra/
│   └── docker-compose.yml   Postgres + pgbouncer + Redis
└── data/           Gitignored: source XLSX, generated artifacts
```

The 18-table schema groups into 5 layers: **taxonomy** (brands, categories), **catalog** (products + aliases + images), **ingestion** (staging), **supply chain** (manufacturers, distributors, pricing, fulfillment), and **commerce** (orders, shipments, tax).

## Prerequisites

- Node.js 22+ (a `.nvmrc` is provided)
- pnpm 10
- Docker (for the local Postgres / pgbouncer / Redis stack)
- `dbmate` — `brew install dbmate` on macOS

## Quick start

```bash
# 1. Install
pnpm install

# 2. Configure env
cp .env.example .env
# fill in DATABASE_URL, DATABASE_POOL_URL, REDIS_URL, ADMIN_BEARER_TOKEN, etc.

# 3. Start the local stack (postgres + pgbouncer + redis)
pnpm db:up

# 4. Apply schema migrations
pnpm db:migrate

# 5. Load staging data (XLSX → staging_raw_skus, via Postgres COPY)
pnpm -F @nurtique/agent import:staging

# 6. Seed brands (auto-derived from staging.raw_brand)
docker compose -f infra/docker-compose.yml exec -T postgres \
  psql -U nurtique -d nurtique < db/seeds/001_brands.sql

# 7. Run the curation pipeline (staging → products)
docker compose -f infra/docker-compose.yml exec -T postgres \
  psql -U nurtique -d nurtique < apps/agent/sql/curate.sql

# 8. Run the apps
pnpm -F @nurtique/api dev    # http://localhost:4000
pnpm -F @nurtique/web dev    # http://localhost:3000
```

## Database

### Migrations

```bash
pnpm db:new <name>     # create a new migration
pnpm db:migrate        # apply pending
pnpm db:rollback       # roll back the last
pnpm db:status         # show applied vs. pending
pnpm db:psql           # open psql in the postgres container
```

### Shared normalization functions

Two `IMMUTABLE` SQL functions are defined as schema migrations and reused by the seed, the curation pipeline, and the search service:

- **`brand_slug(text)`** — collapses brand-name variants to a URL-safe slug (`Bell & Gossett` → `bell-gossett`).
- **`part_norm(text)`** — collapses part-number variants to a tight match key (`186094-LF` → `186094LF`; uppercase, no separators).

Both are defined once at the database layer, so the ingestion script, curation SQL, and API search all share the same definition — no drift between SQL and application code.

### Search

Postgres-native, 4-mode fallback (escalates on no-results):

1. **Exact** — `part_number_norm = part_norm(q)`
2. **Prefix** — `part_number_norm LIKE part_norm(q) || '%'`
3. **Fuzzy** — `pg_trgm` `%` operator, ranked by `similarity()`
4. **Full-text** — `search_vector @@ websearch_to_tsquery('english', q)`

`search_vector` is a `TSVECTOR` maintained by a `BEFORE INSERT OR UPDATE` trigger on `products`, weighted A/B/C: part number → A, title/model → B, description → C.

### Curation pipeline

`apps/agent/sql/curate.sql` is the source of truth. One transaction, six CTE-staged steps:

1. Filter staging rows whose normalized part number is ≥3 chars.
2. Resolve brand via `brand_aliases.alias_norm = brand_slug(raw_brand)`.
3. Normalize part numbers.
4. Compute a quality score (base 20 + signal bonuses for cross-reference, description, category, multi-source).
5. Promote rows scoring ≥50.
6. Dedupe by `(brand, part)` and back-link contributing staging rows.

Idempotent via `ON CONFLICT DO NOTHING` — safe to re-run as staging grows.

## API

| Method | Path | Description |
|---|---|---|
| `GET` | `/api/health` | DB + Redis liveness — 200/503 with structured body |
| `GET` | `/api/search?q=&limit=` | Search the curated catalog (rate-limited 30 req/min/IP) |

Layered architecture: routes → services → db. Routes are thin HTTP adapters with Zod validation at every input boundary; services contain pure logic; `db` wraps Kysely over a `pg.Pool` through pgbouncer (`:6432`).

Hardening:
- `x-powered-by` disabled
- Pino redacts `authorization`, `cookie`, `x-api-key` headers
- Sliding-window Redis rate limit on `/api/search`
- Fail-open if Redis is unreachable (warn-logged; API stays up)
- Graceful shutdown on `SIGTERM`/`SIGINT` with 10-second force-exit guard

## Apps

| Package | Purpose |
|---|---|
| `@nurtique/api` | Express API. Health + search endpoints. |
| `@nurtique/web` | Next.js storefront. Home + search results page (server-rendered). |
| `@nurtique/agent` | Operational scripts. Bulk staging import and curation runners. |
| `@nurtique/shared` | TypeScript wire types shared between API and consumers. |

## Scripts

| Script | Description |
|---|---|
| `pnpm format` | Biome format `--write` |
| `pnpm lint` | Biome lint |
| `pnpm check` | Biome check (format + lint) |
| `pnpm typecheck` | `tsc --noEmit` across all workspaces |
| `pnpm test` | Workspace-aware test runner (not yet configured) |
| `pnpm db:up` / `db:down` / `db:logs` | Start/stop/tail the Docker stack |
| `pnpm db:psql` | Open psql in the postgres container |
| `pnpm db:migrate` / `db:rollback` / `db:new` / `db:status` / `db:dump` | dbmate |

## Day-by-day progress

- **Day 1** — Docker stack (Postgres 16, pgbouncer, Redis), 18-table initial schema, AWS S3 buckets, scoped IAM user.
- **Day 2** — Staging ingestion. XLSX → `staging_raw_skus` via Postgres COPY, streamed. 316,957 raw SKUs imported.
- **Day 3** — Curation pipeline. `brand_slug()` and `part_norm()` shared normalization functions, brand seeding (1,354 brands auto-derived), curation SQL promotes 7,234 quality-scored products. 309,723 rows stay in staging as the score-ranked backlog.
- **Day 4** — Express API. Health + 4-mode search with Kysely, Zod-validated boundaries, sliding-window Redis rate limit.
- **Day 5** — Storefront. Next.js 16 + Tailwind, server-rendered search slice. `@nurtique/shared` extracted as the API ↔ consumer types contract.

## License

Copyright © 2026 Nurtique. All rights reserved.

Source is published for reference. No license to copy, modify, or redistribute is granted.
