import { app } from './app.js';
  import { config } from './config/index.js';
  import { logger } from './logger.js';
  
  const server = app.listen(config.PORT, () => {
    logger.info({ port: config.PORT, env: config.NODE_ENV }, 'API listening');
  });

  const shutdown = (signal: string) => {
    logger.info({ signal }, 'Shutting down');
    server.close(() => process.exit(0));
    // Hard exit after 10s if close() hangs (a hung connection).
    setTimeout(() => process.exit(1), 10_000).unref();
  };
  
  process.on('SIGTERM', () => shutdown('SIGTERM'));
  process.on('SIGINT', () => shutdown('SIGINT'));