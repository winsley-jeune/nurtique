import type { ReactNode } from 'react';
  import './globals.css';

  export const metadata = {
    title: 'Nurtique',
    description: 'Industrial pump seals and HVAC controls.',
  };

  export default function RootLayout({ children }: { children: ReactNode }) {
    return (
      <html lang="en">
        <body className="min-h-screen bg-white text-gray-900 antialiased">
          {children}
        </body>
      </html> 
    );
  }