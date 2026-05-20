import express from 'express';
  import { pinoHttp } from 'pino-http';
  import { logger } from './logger.js';
  import { errorHandler } from './middleware/error.js';
  import { rateLimit } from './middleware/rateLimit.js';
  import healthRouter from './routes/health.js';
  import searchRouter from './routes/search.js';

  export const app = express();

  app.disable('x-powered-by');

  app.use(pinoHttp({ logger }));
  app.use(express.json());

  app.use('/api/health', healthRouter);

  // Rate-limit search at 30 req/min/IP per MASTER_PLAN section 6.
  app.use(
    '/api/search',
    rateLimit({ windowSec: 60, max: 30, keyPrefix: 'rl:search' }),
    searchRouter,
  );

  app.use(errorHandler);