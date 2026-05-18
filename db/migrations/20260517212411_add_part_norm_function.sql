-- migrate:up

-- Shared part-number normalization: strip every non-alphanumeric and uppercase,
-- so "186094-LF", "186094 LF" and "186094lf" collapse to one match key.
-- Reused by db/seeds and the curation pipeline. Validity rule downstream:
-- a part number is usable only if length(part_norm(...)) >= 3.
CREATE OR REPLACE FUNCTION part_norm(s text) RETURNS text
  LANGUAGE sql IMMUTABLE AS $$
  SELECT upper(regexp_replace(trim(coalesce(s, '')), '[^a-z0-9]+', '', 'gi'))
$$;

-- migrate:down
DROP FUNCTION IF EXISTS part_norm(text);
