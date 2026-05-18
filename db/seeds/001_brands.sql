-- Seed: brands + brand_aliases, auto-derived from staging_raw_skus.
-- Each distinct slug-normalized raw_brand becomes one canonical brand
-- (case/punctuation variants collapse). All start brand_type='unknown';
-- top brands get hand-refined in a later pass. Idempotent.
-- Requires brand_slug() from the add_brand_slug_function migration.

-- One canonical brand per distinct slug; name = most common raw casing.
INSERT INTO brands (name, slug, brand_type)
SELECT
  (array_agg(raw_brand ORDER BY cnt DESC, raw_brand))[1],
  brand_slug(raw_brand),
  'unknown'
FROM (
  SELECT raw_brand, count(*) AS cnt
  FROM staging_raw_skus
  WHERE trim(coalesce(raw_brand, '')) <> ''
  GROUP BY raw_brand
) t
WHERE brand_slug(raw_brand) <> ''
GROUP BY brand_slug(raw_brand)
ON CONFLICT (slug) DO NOTHING;

-- brand_aliases seeded 1:1 with brands; alias_norm = slug is the lookup key.
-- Hard semantic aliases ("B&G" -> Bell & Gossett) get added later as extra
-- rows pointing at existing brands.
INSERT INTO brand_aliases (brand_id, alias, alias_norm)
SELECT id, name, slug
FROM brands
ON CONFLICT (alias_norm) DO NOTHING;
