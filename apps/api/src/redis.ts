import { Redis } from 'ioredis';
  import { config } from './config/index.js';
  import { logger } from './logger.js';

  export const redis = new Redis(config.REDIS_URL, {
    enableOfflineQueue: false,
    maxRetriesPerRequest: 1,
  });

  redis.on('error', (err) => {
    logger.warn({ err: err.message }, 'Redis error');
  });