// Wire types — the contract between the API and any consumer (web, mobile, scripts).
  // Internal types (Kysely schemas, service signatures) live with their respective apps.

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
    query: string;
    mode: MatchMode;
    results: SearchResult[];
  }