import type { NextConfig } from 'next';

  const nextConfig: NextConfig = {
    reactStrictMode: true,
    transpilePackages: ['@nurtique/shared'],
  };
  
  export default nextConfig;