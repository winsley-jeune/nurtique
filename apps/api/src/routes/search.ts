import { Router } from 'express';
  import { z } from 'zod';
  import type { SearchResponse } from '@nurtique/shared';
  import { search } from '../services/search.js';

  const SearchQuery = z.object({
    q: z.string().min(2).max(100),
    limit: z.coerce.number().int().min(1).max(100).default(20),
  });

  const router = Router();

  router.get('/', async (req, res) => {
    const parsed = SearchQuery.safeParse(req.query);
    if (!parsed.success) {
      res.status(400).json({
        error: 'invalid_query',
        issues: parsed.error.issues.map((i) => ({
          path: i.path.join('.'),
          message: i.message,
        })),
      });
      return; 
    }
    const { q, limit } = parsed.data;
    const result = await search({ query: q, limit });
    const response: SearchResponse = { query: q, ...result };
    res.json(response);
  });

  export default router;