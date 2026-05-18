-- Curation: staging_raw_skus -> products. Promotes rows scoring >= 50
-- (the signal-rich ~7K); the rest stay in staging as the backlog.
-- Re-runnable: ON CONFLICT preserves existing product ids.
-- See MASTER_PLAN.md section 4.

\set ON_ERROR_STOP on

BEGIN;

WITH scored AS (
  -- Steps 1-3: filter to >=3-char part numbers, resolve brand, normalize part.
  SELECT
    s.id                              AS staging_id,
    ba.brand_id                       AS brand_id,
    s.raw_part_number                 AS raw_part_number,
    part_norm(s.raw_part_number)      AS pnorm,
    nullif(trim(s.raw_description), '') AS descr,
    -- Step 5: quality score (base 20 + signal bonuses).
    20
      + CASE WHEN s.source LIKE '%|%' THEN 30 ELSE 0 END
      + CASE WHEN trim(coalesce(s.aftermarket_part, '')) <> '' THEN 20 ELSE 0 END
      + CASE WHEN length(trim(coalesce(s.raw_description, ''))) >= 20 THEN 20 ELSE 0 END
      + CASE WHEN trim(coalesce(s.category_hint, '')) NOT IN ('', 'mixed') THEN 10 ELSE 0 END
      AS score
  FROM staging_raw_skus s
  JOIN brand_aliases ba ON ba.alias_norm = brand_slug(s.raw_brand)
  WHERE length(part_norm(s.raw_part_number)) >= 3
),
promotable AS (
  -- Step 6: promotion gate.
  SELECT * FROM scored WHERE score >= 50
),
deduped AS (
  -- Step 4: one canonical row per (brand, part) — highest score wins.
  SELECT DISTINCT ON (brand_id, pnorm)
    brand_id, pnorm, raw_part_number, descr, score
  FROM promotable
  ORDER BY brand_id, pnorm, score DESC, staging_id
)
INSERT INTO products (
  brand_id, part_number, part_number_norm,
  title, description, status, is_buyable, data_quality_score, first_seen_at
)
SELECT
  d.brand_id,
  d.raw_part_number,
  d.pnorm,
  b.name || ' ' || d.raw_part_number,
  d.descr,
  'sourced',
  false,
  d.score,
  now()
FROM deduped d
JOIN brands b ON b.id = d.brand_id
ON CONFLICT (brand_id, part_number_norm) DO NOTHING;

-- Back-link every contributing staging row to the product it produced.
UPDATE staging_raw_skus s
SET promoted_to_id = p.id,
    promoted_at    = now()
FROM brand_aliases ba, products p
WHERE ba.alias_norm      = brand_slug(s.raw_brand)
  AND p.brand_id         = ba.brand_id
  AND p.part_number_norm = part_norm(s.raw_part_number)
  AND s.promoted_to_id IS NULL
  AND length(part_norm(s.raw_part_number)) >= 3;

COMMIT;
