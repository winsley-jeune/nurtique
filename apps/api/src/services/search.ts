import { sql } from 'kysely';
  import { db } from '../db/index.js';

  export type MatchMode = 'exact' | 'prefix' | 'fuzzy' | 'fulltext' | 'no_results';
  
  export interface SearchResult {
    id: string;
    brand_id: string;
    brand_name: string;
    brand_slug: string;
    part_number: string;
    title: string; 
    data_quality_score: number;
  }

  export interface SearchResponse {
    mode: MatchMode;
    results: SearchResult[];
  }
  
  interface SearchInput {
    query: string;
    limit: number;
  }

  const baseSelect = () =>
    db
      .selectFrom('products')
      .innerJoin('brands', 'brands.id', 'products.brand_id')
      .select([
        'products.id',
        'products.brand_id',
        'brands.name as brand_name',
        'brands.slug as brand_slug',
        'products.part_number',
        'products.title',
        'products.data_quality_score',
      ]);
  
  export async function search({ query, limit }: SearchInput): Promise<SearchResponse> {
    // Mode 1: exact match on normalized part number.
    const exact = await baseSelect()
      .where('products.part_number_norm', '=', sql<string>`part_norm(${query})`)
      .orderBy('products.data_quality_score', 'desc')
      .limit(limit)
      .execute();
    if (exact.length > 0) return { mode: 'exact', results: exact };
  
    // Mode 1b: prefix — Kysely's typed LIKE with a SQL-expression value.
    const prefix = await baseSelect()
      .where('products.part_number_norm', 'like', sql<string>`part_norm(${query}) || '%'`)
      .orderBy('products.data_quality_score', 'desc')
      .limit(limit)
      .execute();
    if (prefix.length > 0) return { mode: 'prefix', results: prefix };

    // Mode 2: trigram fuzzy — pg_trgm % operator, typed boolean.
    const fuzzy = await baseSelect()
      .where(sql<boolean>`products.part_number_norm % part_norm(${query})`)
      .orderBy(sql`similarity(products.part_number_norm, part_norm(${query}))`, 'desc')
      .limit(limit)
      .execute();
    if (fuzzy.length > 0) return { mode: 'fuzzy', results: fuzzy };

    // Mode 3: full-text — @@ operator, typed boolean.
    const fulltext = await baseSelect()
      .where(sql<boolean>`products.search_vector @@ websearch_to_tsquery('english', ${query})`)
      .orderBy(
        sql`ts_rank(products.search_vector, websearch_to_tsquery('english', ${query}))`,
        'desc',
      )
      .limit(limit)
      .execute();
    if (fulltext.length > 0) return { mode: 'fulltext', results: fulltext };

    return { mode: 'no_results', results: [] };
  }