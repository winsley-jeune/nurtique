import { Kysely, PostgresDialect, type ColumnType, type Generated } from 'kysely';
  import pg from 'pg';
  import { config } from '../config/index.js';

  // ---- Schema types -----------------------------------------------------------
  // Hand-written for the three tables the search endpoint touches.
  // bigint columns are typed `string` (pg's default — avoids JS Number precision loss).

  type Timestamp = ColumnType<Date, Date | string | undefined, Date | string>;
  
  export interface Database {
    products: ProductsTable;
    brands: BrandsTable;
    brand_aliases: BrandAliasesTable;
  }
  
  export interface ProductsTable {
    id: Generated<string>;
    brand_id: string;
    category_id: string | null;
    part_number: string;
    part_number_norm: string;
    model: string | null;
    model_norm: string | null;
    title: string;
    description: string | null;
    short_summary: string | null;
    primary_image_url: string | null;
    thumbnail_url: string | null;
    status: 'sourced' | 'verified' | 'live' | 'delisted';
    is_buyable: boolean;
    data_quality_score: number;
    search_vector: string | null;
    created_at: Timestamp;
    updated_at: Timestamp;
    first_seen_at: Timestamp | null;
    last_verified_at: Timestamp | null;
  }
  
  export interface BrandsTable {
    id: Generated<string>;
    name: string;
    slug: string;
    parent_company: string | null;
    website: string | null;
    brand_type: 'oem' | 'aftermarket' | 'house' | 'unknown';
    authorized_for_resale: boolean;
    created_at: Timestamp;
    updated_at: Timestamp;
  }
  
  export interface BrandAliasesTable {
    id: Generated<string>;
    brand_id: string;
    alias: string;
    alias_norm: string;
  }
  
  // ---- Kysely instance --------------------------------------------------------

  const { Pool } = pg;

  const pool = new Pool({
    connectionString: config.DATABASE_POOL_URL,
    max: 10,
  });

  export const db = new Kysely<Database>({
    dialect: new PostgresDialect({ pool }),
  });