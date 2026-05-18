-- migrate:up

-- Shared brand-name normalization. Reused by db/seeds/001_brands.sql and the
-- curation pipeline to match staging_raw_skus.raw_brand against
-- brand_aliases.alias_norm -- single source of truth, keep it here.
CREATE OR REPLACE FUNCTION brand_slug(s text) RETURNS text
  LANGUAGE sql IMMUTABLE AS $$
  SELECT trim(both '-' from lower(
    regexp_replace(trim(coalesce(s, '')), '[^a-z0-9]+', '-', 'gi')
  ))
$$;

-- migrate:down
DROP FUNCTION IF EXISTS brand_slug(text);
