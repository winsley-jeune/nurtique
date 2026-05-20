import { Router } from 'express';
  import { sql } from 'kysely';
  import { db } from '../db/index.js';
  import { redis } from '../redis.js';

  const router = Router();
  
  router.get('/', async (_req, res) => {
    const dbOk = await sql`SELECT 1`.execute(db).then(() => true).catch(() => false);
    const redisOk = await redis.ping().then(() => true).catch(() => false);
    const allOk = dbOk && redisOk;
    res.status(allOk ? 200 : 503).json({
      status: allOk ? 'ok' : 'degraded',
      db: dbOk ? 'ok' : 'unreachable',
      redis: redisOk ? 'ok' : 'unreachable',
    }); 
  });

  export default router;