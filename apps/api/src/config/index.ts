import { resolve } from 'node:path';
  import dotenv from 'dotenv';
  import { z } from 'zod';
  
  dotenv.config({ path: resolve(import.meta.dirname, '../../../../.env') });

  const EnvSchema = z.object({
    NODE_ENV: z.enum(['development', 'production', 'test']).default('development'),
    PORT: z.coerce.number().int().positive().default(4000),
    DATABASE_POOL_URL: z.string().min(1),
    REDIS_URL: z.string().min(1),
    ADMIN_BEARER_TOKEN: z.string().min(1),
  });

  const parsed = EnvSchema.safeParse(process.env);
  
  if (!parsed.success) {
    console.error('Invalid environment configuration:');
    for (const issue of parsed.error.issues) {
      console.error(`  ${issue.path.join('.') || '(root)'}: ${issue.message}`);
    }
    process.exit(1);
  } 

  export const config = Object.freeze(parsed.data);
  export type Config = typeof config;