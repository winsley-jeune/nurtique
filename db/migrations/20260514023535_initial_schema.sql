-- migrate:up

-- ============================================================
-- Extensions
-- ============================================================
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;

-- ============================================================
-- Reusable updated_at trigger
-- ============================================================
CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ============================================================
-- 5.2 Taxonomy: brands, brand_aliases, categories
-- ============================================================
CREATE TABLE brands (
  id                    BIGSERIAL PRIMARY KEY,
  name                  TEXT NOT NULL,
  slug                  CITEXT NOT NULL UNIQUE,
  parent_company        TEXT,
  website               TEXT,
  brand_type            TEXT NOT NULL CHECK (brand_type IN ('oem','aftermarket','house','unknown')),
  authorized_for_resale BOOLEAN NOT NULL DEFAULT FALSE,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_brands_slug ON brands(slug);
CREATE INDEX idx_brands_type ON brands(brand_type);
CREATE TRIGGER trg_brands_updated_at BEFORE UPDATE ON brands
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE brand_aliases (
  id         BIGSERIAL PRIMARY KEY,
  brand_id   BIGINT NOT NULL REFERENCES brands(id) ON DELETE CASCADE,
  alias      TEXT NOT NULL,
  alias_norm CITEXT NOT NULL UNIQUE
);
CREATE INDEX idx_brand_aliases_norm  ON brand_aliases(alias_norm);
CREATE INDEX idx_brand_aliases_brand ON brand_aliases(brand_id);

CREATE TABLE categories (
  id            BIGSERIAL PRIMARY KEY,
  parent_id     BIGINT REFERENCES categories(id) ON DELETE SET NULL,
  name          TEXT NOT NULL,
  slug          CITEXT NOT NULL UNIQUE,
  description   TEXT,
  display_order INTEGER NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_categories_parent ON categories(parent_id);
CREATE INDEX idx_categories_slug   ON categories(slug);
CREATE TRIGGER trg_categories_updated_at BEFORE UPDATE ON categories
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ============================================================
-- 5.3 Catalog: products (+ search vector), part_number_aliases, product_images
-- ============================================================
CREATE TABLE products (
  id                 BIGSERIAL PRIMARY KEY,
  brand_id           BIGINT NOT NULL REFERENCES brands(id),
  category_id        BIGINT REFERENCES categories(id) ON DELETE SET NULL,
  part_number        TEXT NOT NULL,
  part_number_norm   CITEXT NOT NULL,
  model              TEXT,
  model_norm         CITEXT,
  title              TEXT NOT NULL,
  description        TEXT,
  short_summary      TEXT,
  primary_image_url  TEXT,
  thumbnail_url      TEXT,
  status             TEXT NOT NULL DEFAULT 'sourced'
                       CHECK (status IN ('sourced','verified','live','delisted')),
  is_buyable         BOOLEAN NOT NULL DEFAULT FALSE,
  data_quality_score SMALLINT NOT NULL DEFAULT 0
                       CHECK (data_quality_score BETWEEN 0 AND 100),
  search_vector      TSVECTOR,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  first_seen_at      TIMESTAMPTZ,
  last_verified_at   TIMESTAMPTZ,
  UNIQUE (brand_id, part_number_norm)
);
CREATE INDEX idx_products_search_vec ON products USING GIN (search_vector);
CREATE INDEX idx_products_part_trgm  ON products USING GIN (part_number_norm gin_trgm_ops);
CREATE INDEX idx_products_title_trgm ON products USING GIN (title gin_trgm_ops);
CREATE INDEX idx_products_brand      ON products(brand_id);
CREATE INDEX idx_products_category   ON products(category_id);
CREATE INDEX idx_products_status_buy ON products(status, is_buyable) WHERE is_buyable = TRUE;
CREATE INDEX idx_products_quality    ON products(data_quality_score DESC);
CREATE TRIGGER trg_products_updated_at BEFORE UPDATE ON products
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE OR REPLACE FUNCTION products_search_vector_update() RETURNS trigger AS $$
BEGIN
  NEW.search_vector :=
    setweight(to_tsvector('english', COALESCE(NEW.part_number, '')), 'A') ||
    setweight(to_tsvector('english', COALESCE(NEW.model, '')),       'B') ||
    setweight(to_tsvector('english', COALESCE(NEW.title, '')),       'B') ||
    setweight(to_tsvector('english', COALESCE(NEW.description, '')), 'C');
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_products_search_vector
  BEFORE INSERT OR UPDATE OF part_number, model, title, description ON products
  FOR EACH ROW EXECUTE FUNCTION products_search_vector_update();

CREATE TABLE part_number_aliases (
  id                BIGSERIAL PRIMARY KEY,
  product_id        BIGINT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  brand_id          BIGINT NOT NULL REFERENCES brands(id),
  alias_part_number TEXT NOT NULL,
  alias_part_norm   CITEXT NOT NULL,
  alias_type        TEXT NOT NULL
                      CHECK (alias_type IN ('oem','aftermarket','replacement','superseded')),
  source            TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (product_id, brand_id, alias_part_norm)
);
CREATE INDEX idx_alias_part_norm ON part_number_aliases(alias_part_norm);
CREATE INDEX idx_alias_trgm      ON part_number_aliases USING GIN (alias_part_norm gin_trgm_ops);
CREATE INDEX idx_alias_product   ON part_number_aliases(product_id);
CREATE INDEX idx_alias_brand     ON part_number_aliases(brand_id);

CREATE TABLE product_images (
  id            BIGSERIAL PRIMARY KEY,
  product_id    BIGINT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  image_url     TEXT NOT NULL,
  thumbnail_url TEXT,
  image_type    TEXT NOT NULL DEFAULT 'product'
                  CHECK (image_type IN ('product','diagram','label','installation')),
  source        TEXT,
  display_order INTEGER NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_images_product ON product_images(product_id);
CREATE INDEX idx_images_type    ON product_images(image_type);

-- ============================================================
-- 5.4 Ingestion: staging_raw_skus
-- ============================================================
CREATE TABLE staging_raw_skus (
  id                BIGSERIAL PRIMARY KEY,
  source            TEXT NOT NULL,
  source_url        TEXT,
  raw_brand         TEXT,
  raw_part_number   TEXT,
  raw_description   TEXT,
  aftermarket_brand TEXT,
  aftermarket_part  TEXT,
  category_hint     TEXT,
  raw_payload       JSONB,
  scraped_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  promoted_to_id    BIGINT REFERENCES products(id) ON DELETE SET NULL,
  promoted_at       TIMESTAMPTZ,
  rejected_reason   TEXT
);
CREATE INDEX idx_staging_source     ON staging_raw_skus(source);
CREATE INDEX idx_staging_brand_part ON staging_raw_skus(raw_brand, raw_part_number);
CREATE INDEX idx_staging_unpromoted ON staging_raw_skus(promoted_to_id) WHERE promoted_to_id IS NULL;
CREATE INDEX idx_staging_scraped_at ON staging_raw_skus(scraped_at);

-- ============================================================
-- 5.5 Supply chain: manufacturers, outreach_events, distributors, pricing, product_fulfillment
-- (distributors defined before pricing because pricing FKs to distributors)
-- ============================================================
CREATE TABLE manufacturers (
  id                     BIGSERIAL PRIMARY KEY,
  brand_id               BIGINT NOT NULL REFERENCES brands(id),
  legal_name             TEXT NOT NULL,
  website                TEXT,
  primary_contact_name   TEXT,
  primary_contact_email  CITEXT,
  primary_contact_phone  TEXT,
  address_line1          TEXT,
  address_line2          TEXT,
  city                   TEXT,
  state                  TEXT,
  postal_code            TEXT,
  country                TEXT NOT NULL DEFAULT 'US',
  outreach_status        TEXT NOT NULL DEFAULT 'unreached'
                           CHECK (outreach_status IN
                             ('unreached','contacted','in_discussion','authorized','declined','dormant')),
  minimum_order_dollars  INTEGER,
  payment_terms          TEXT
                           CHECK (payment_terms IS NULL OR payment_terms IN
                             ('CC_PREPAY','NET_15','NET_30','NET_60','OTHER')),
  typical_lead_time_days SMALLINT,
  notes                  TEXT,
  created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at             TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_manufacturers_brand  ON manufacturers(brand_id);
CREATE INDEX idx_manufacturers_status ON manufacturers(outreach_status);
CREATE INDEX idx_manufacturers_email  ON manufacturers(primary_contact_email);
CREATE TRIGGER trg_manufacturers_updated_at BEFORE UPDATE ON manufacturers
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE outreach_events (
  id              BIGSERIAL PRIMARY KEY,
  manufacturer_id BIGINT NOT NULL REFERENCES manufacturers(id) ON DELETE CASCADE,
  event_type      TEXT NOT NULL
                    CHECK (event_type IN
                      ('email_sent','email_received','call_outbound','call_inbound',
                       'meeting','note','authorized','declined','contract_signed','document_received')),
  direction       TEXT CHECK (direction IS NULL OR direction IN ('outbound','inbound')),
  contact_name    TEXT,
  contact_email   CITEXT,
  subject         TEXT,
  body            TEXT,
  attachments     JSONB,
  event_at        TIMESTAMPTZ NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_outreach_manufacturer ON outreach_events(manufacturer_id);
CREATE INDEX idx_outreach_event_at     ON outreach_events(event_at DESC);
CREATE INDEX idx_outreach_type         ON outreach_events(event_type);

CREATE TABLE distributors (
  id                BIGSERIAL PRIMARY KEY,
  name              TEXT NOT NULL,
  slug              CITEXT NOT NULL UNIQUE,
  contact_email     CITEXT,
  contact_phone     TEXT,
  api_endpoint      TEXT,
  api_key_secret    TEXT,
  order_method      TEXT NOT NULL
                      CHECK (order_method IN ('api','email','portal_manual')),
  blind_shipping    BOOLEAN NOT NULL DEFAULT TRUE,
  net_payment_terms TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_distributors_slug ON distributors(slug);
CREATE TRIGGER trg_distributors_updated_at BEFORE UPDATE ON distributors
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE pricing (
  id              BIGSERIAL PRIMARY KEY,
  product_id      BIGINT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  manufacturer_id BIGINT REFERENCES manufacturers(id),
  distributor_id  BIGINT REFERENCES distributors(id),
  wholesale_cents INTEGER NOT NULL CHECK (wholesale_cents >= 0),
  list_cents      INTEGER CHECK (list_cents IS NULL OR list_cents >= 0),
  map_cents       INTEGER CHECK (map_cents IS NULL OR map_cents >= 0),
  retail_cents    INTEGER CHECK (retail_cents IS NULL OR retail_cents >= 0),
  currency        CHAR(3) NOT NULL DEFAULT 'USD',
  effective_from  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  effective_to    TIMESTAMPTZ,
  source_document TEXT,
  notes           TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK ((manufacturer_id IS NOT NULL) <> (distributor_id IS NOT NULL)),
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);
CREATE INDEX idx_pricing_product      ON pricing(product_id);
CREATE INDEX idx_pricing_manufacturer ON pricing(manufacturer_id);
CREATE INDEX idx_pricing_distributor  ON pricing(distributor_id);
CREATE INDEX idx_pricing_current      ON pricing(product_id) WHERE effective_to IS NULL;

CREATE TABLE product_fulfillment (
  id              BIGSERIAL PRIMARY KEY,
  product_id      BIGINT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  distributor_id  BIGINT NOT NULL REFERENCES distributors(id),
  distributor_sku TEXT,
  wholesale_cents INTEGER NOT NULL CHECK (wholesale_cents >= 0),
  shipping_cents  INTEGER NOT NULL DEFAULT 0 CHECK (shipping_cents >= 0),
  lead_time_days  SMALLINT,
  in_stock        BOOLEAN NOT NULL DEFAULT TRUE,
  is_primary      BOOLEAN NOT NULL DEFAULT FALSE,
  last_checked_at TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (product_id, distributor_id)
);
CREATE INDEX idx_fulfillment_product       ON product_fulfillment(product_id);
CREATE INDEX idx_fulfillment_distributor   ON product_fulfillment(distributor_id);
CREATE UNIQUE INDEX idx_fulfillment_one_primary
  ON product_fulfillment(product_id) WHERE is_primary = TRUE;
CREATE INDEX idx_fulfillment_in_stock      ON product_fulfillment(product_id) WHERE in_stock = TRUE;
CREATE TRIGGER trg_fulfillment_updated_at BEFORE UPDATE ON product_fulfillment
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ============================================================
-- 5.6 Commerce: orders, order_items, shipments, shipment_items, tax_rates, tax_nexus
-- ============================================================
CREATE TABLE orders (
  id                       BIGSERIAL PRIMARY KEY,
  order_number             TEXT NOT NULL UNIQUE,
  customer_email           CITEXT NOT NULL,
  customer_name            TEXT NOT NULL,
  customer_phone           TEXT,
  billing_line1            TEXT NOT NULL,
  billing_line2            TEXT,
  billing_city             TEXT NOT NULL,
  billing_state            TEXT NOT NULL,
  billing_postal_code      TEXT NOT NULL,
  billing_country          CHAR(2) NOT NULL DEFAULT 'US',
  shipping_line1           TEXT NOT NULL,
  shipping_line2           TEXT,
  shipping_city            TEXT NOT NULL,
  shipping_state           TEXT NOT NULL,
  shipping_postal_code     TEXT NOT NULL,
  shipping_country         CHAR(2) NOT NULL DEFAULT 'US',
  subtotal_cents           INTEGER NOT NULL CHECK (subtotal_cents >= 0),
  shipping_cents           INTEGER NOT NULL DEFAULT 0 CHECK (shipping_cents >= 0),
  tax_cents                INTEGER NOT NULL DEFAULT 0 CHECK (tax_cents >= 0),
  discount_cents           INTEGER NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
  total_cents              INTEGER NOT NULL CHECK (total_cents >= 0),
  currency                 CHAR(3) NOT NULL DEFAULT 'USD',
  status                   TEXT NOT NULL DEFAULT 'pending'
                             CHECK (status IN
                               ('pending','paid','processing','partially_shipped',
                                'shipped','delivered','cancelled','refunded')),
  payment_method           TEXT
                             CHECK (payment_method IS NULL OR payment_method IN
                               ('stripe_card','stripe_ach','check','wire','purchase_order')),
  stripe_payment_intent_id TEXT,
  customer_notes           TEXT,
  internal_notes           TEXT,
  placed_at                TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  paid_at                  TIMESTAMPTZ,
  cancelled_at             TIMESTAMPTZ,
  created_at               TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_orders_email     ON orders(customer_email);
CREATE INDEX idx_orders_status    ON orders(status);
CREATE INDEX idx_orders_placed_at ON orders(placed_at DESC);
CREATE INDEX idx_orders_stripe_pi ON orders(stripe_payment_intent_id);
CREATE TRIGGER trg_orders_updated_at BEFORE UPDATE ON orders
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE order_items (
  id                  BIGSERIAL PRIMARY KEY,
  order_id            BIGINT NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
  product_id          BIGINT NOT NULL REFERENCES products(id),
  pricing_id          BIGINT REFERENCES pricing(id),
  fulfillment_id      BIGINT REFERENCES product_fulfillment(id),
  product_part_number TEXT NOT NULL,
  product_title       TEXT NOT NULL,
  unit_price_cents    INTEGER NOT NULL CHECK (unit_price_cents >= 0),
  quantity            INTEGER NOT NULL CHECK (quantity > 0),
  line_total_cents    INTEGER NOT NULL CHECK (line_total_cents >= 0),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_order_items_order       ON order_items(order_id);
CREATE INDEX idx_order_items_product     ON order_items(product_id);
CREATE INDEX idx_order_items_fulfillment ON order_items(fulfillment_id);

CREATE TABLE shipments (
  id                    BIGSERIAL PRIMARY KEY,
  order_id              BIGINT NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  distributor_id        BIGINT NOT NULL REFERENCES distributors(id),
  distributor_order_ref TEXT,
  carrier               TEXT
                          CHECK (carrier IS NULL OR carrier IN
                            ('UPS','FedEx','USPS','DHL','FreightLine','OnTrac','distributor_truck','other')),
  service               TEXT,
  tracking_number       TEXT,
  tracking_url          TEXT,
  status                TEXT NOT NULL DEFAULT 'pending'
                          CHECK (status IN
                            ('pending','submitted_to_distributor','accepted','shipped',
                             'in_transit','delivered','returned','failed')),
  submitted_at          TIMESTAMPTZ,
  shipped_at            TIMESTAMPTZ,
  delivered_at          TIMESTAMPTZ,
  cost_cents            INTEGER,
  notes                 TEXT,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_shipments_order       ON shipments(order_id);
CREATE INDEX idx_shipments_status      ON shipments(status);
CREATE INDEX idx_shipments_tracking    ON shipments(tracking_number);
CREATE INDEX idx_shipments_distributor ON shipments(distributor_id);
CREATE TRIGGER trg_shipments_updated_at BEFORE UPDATE ON shipments
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE shipment_items (
  id            BIGSERIAL PRIMARY KEY,
  shipment_id   BIGINT NOT NULL REFERENCES shipments(id) ON DELETE CASCADE,
  order_item_id BIGINT NOT NULL REFERENCES order_items(id) ON DELETE CASCADE,
  quantity      INTEGER NOT NULL CHECK (quantity > 0)
);
CREATE INDEX idx_shipment_items_shipment   ON shipment_items(shipment_id);
CREATE INDEX idx_shipment_items_order_item ON shipment_items(order_item_id);

CREATE TABLE tax_rates (
  id                 BIGSERIAL PRIMARY KEY,
  state              CHAR(2) NOT NULL,
  county             TEXT,
  city               TEXT,
  postal_code_prefix TEXT,
  rate_decimal       NUMERIC(7,5) NOT NULL CHECK (rate_decimal >= 0 AND rate_decimal < 1),
  jurisdiction_label TEXT NOT NULL,
  effective_from     DATE NOT NULL,
  effective_to       DATE,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (effective_to IS NULL OR effective_to > effective_from)
);
CREATE INDEX idx_tax_rates_state   ON tax_rates(state);
CREATE INDEX idx_tax_rates_lookup  ON tax_rates(state, postal_code_prefix);
CREATE INDEX idx_tax_rates_current ON tax_rates(state) WHERE effective_to IS NULL;
CREATE TRIGGER trg_tax_rates_updated_at BEFORE UPDATE ON tax_rates
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE tax_nexus (
  id            BIGSERIAL PRIMARY KEY,
  state         CHAR(2) NOT NULL UNIQUE,
  nexus_type    TEXT NOT NULL
                  CHECK (nexus_type IN ('physical','economic','marketplace_facilitator','voluntary')),
  registered_at DATE,
  notes         TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TRIGGER trg_tax_nexus_updated_at BEFORE UPDATE ON tax_nexus
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- migrate:down
DROP TABLE IF EXISTS shipment_items CASCADE;
DROP TABLE IF EXISTS shipments CASCADE;
DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS tax_nexus CASCADE;
DROP TABLE IF EXISTS tax_rates CASCADE;
DROP TABLE IF EXISTS product_fulfillment CASCADE;
DROP TABLE IF EXISTS pricing CASCADE;
DROP TABLE IF EXISTS distributors CASCADE;
DROP TABLE IF EXISTS outreach_events CASCADE;
DROP TABLE IF EXISTS manufacturers CASCADE;
DROP TABLE IF EXISTS staging_raw_skus CASCADE;
DROP TABLE IF EXISTS product_images CASCADE;
DROP TABLE IF EXISTS part_number_aliases CASCADE;
DROP TABLE IF EXISTS products CASCADE;
DROP TABLE IF EXISTS categories CASCADE;
DROP TABLE IF EXISTS brand_aliases CASCADE;
DROP TABLE IF EXISTS brands CASCADE;
DROP FUNCTION IF EXISTS products_search_vector_update();
DROP FUNCTION IF EXISTS set_updated_at();
