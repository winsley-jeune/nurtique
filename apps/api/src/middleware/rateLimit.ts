 import type { RequestHandler } from 'express';
  import { redis } from '../redis.js';
  import { logger } from '../logger.js';

  export interface RateLimitOptions {
    windowSec: number;
    max: number;
    keyPrefix: string;
  } 
  
  export function rateLimit(opts: RateLimitOptions): RequestHandler {
    const { windowSec, max, keyPrefix } = opts;
    return async (req, res, next) => {
      const ip = req.ip ?? 'unknown';
      const key = `${keyPrefix}:${ip}`;
      const now = Date.now();
      const cutoff = now - windowSec * 1000;

      try {
        const pipeline = redis.multi();
        pipeline.zremrangebyscore(key, '-inf', cutoff);  // drop old entries
        pipeline.zcard(key);                              // count remaining
        pipeline.zadd(key, now, `${now}-${Math.random()}`); // add this request
        pipeline.expire(key, windowSec);                  // refresh TTL
        const results = await pipeline.exec();
  
        if (!results) { 
          next();
          return;
        }

        const count = Number(results[1]?.[1] ?? 0);
  
        res.setHeader('X-RateLimit-Limit', String(max));
        res.setHeader('X-RateLimit-Remaining', String(Math.max(0, max - count - 1)));

        if (count >= max) {
          res.setHeader('Retry-After', String(windowSec));
          res.status(429).json({
            error: 'rate_limit_exceeded',
            message: `Too many requests. Limit: ${max} per ${windowSec}s.`,
          });
          return;
        }
  
        next();
      } catch (err) {
        // Fail-open on Redis failure — keep the API alive.
        logger.warn(
          { err: (err as Error).message },
          'Rate limit Redis call failed; failing open',
        );
        next();
      } 
    };
  }