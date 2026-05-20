import pino from 'pino';
  import { config } from './config/index.js';

  export const logger = pino({
    level: config.NODE_ENV === 'production' ? 'info' : 'debug',
    // Belt-and-braces: never log auth headers or cookies, even if they sneak in.
    redact: ['req.headers.authorization', 'req.headers.cookie', 'req.headers["x-api-key"]'],
  });