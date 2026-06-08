import { sql } from 'kysely';
  import type { MatchMode, SearchResult } from '@nurtique/shared';
  import { db } from '../db/index.js';
  
  interface SearchInput {
    query: string;
    limit: number; 
  }

  interface SearchOutput {
    mode: MatchMode;
    results: SearchResult[];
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

  export async function search({ query, limit }: SearchInput): Promise<SearchOutput> {
    const exact = await baseSelect()
      .where('products.part_number_norm', '=', sql<string>`part_norm(${query})`)
      .orderBy('products.data_quality_score', 'desc')
      .limit(limit)
      .execute();
    if (exact.length > 0) return { mode: 'exact', results: exact };
  
    const prefix = await baseSelect()
      .where('products.part_number_norm', 'like', sql<string>`part_norm(${query}) || '%'`)
      .orderBy('products.data_quality_score', 'desc')
      .limit(limit)
      .execute();
    if (prefix.length > 0) return { mode: 'prefix', results: prefix };
  
    const fuzzy = await baseSelect()
      .where(sql<boolean>`products.part_number_norm % part_norm(${query})`)
      .orderBy(sql`similarity(products.part_number_norm, part_norm(${query}))`, 'desc')
      .limit(limit)
      .execute();
    if (fuzzy.length > 0) return { mode: 'fuzzy', results: fuzzy };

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