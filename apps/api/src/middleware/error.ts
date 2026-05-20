import type { ErrorRequestHandler } from 'express';

  // pino-http already logs the request with the error attached, so we just
  // return a sterile JSON 500. Never leak stack traces or internal messages.
  export const errorHandler: ErrorRequestHandler = (_err, _req, res, _next) => {
    res.status(500).json({ error: 'internal_server_error' });
  };
  