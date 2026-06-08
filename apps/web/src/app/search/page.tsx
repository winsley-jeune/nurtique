import Link from 'next/link';
import { redirect } from 'next/navigation';
import type { SearchResponse } from '@nurtique/shared';

const API_URL = process.env.API_URL ?? 'http://localhost:4000';

async function fetchSearch(q: string, limit: number): Promise<SearchResponse | null> {
  const url = new URL('/api/search', API_URL);
  url.searchParams.set('q', q);
  url.searchParams.set('limit', String(limit));
  try {
    const res = await fetch(url, { cache: 'no-store' });
    if (!res.ok) return null;
    return (await res.json()) as SearchResponse;
  } catch {
    return null;
  }
}

export default async function SearchPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; limit?: string }>;
}) {
  const params = await searchParams;
  const q = params.q?.trim() ?? '';
  if (q.length < 2) redirect('/');
  const limit = Math.min(Math.max(Number.parseInt(params.limit ?? '20', 10) || 20, 1), 100);

  const data = await fetchSearch(q, limit);

  return (
    <main className="min-h-screen p-8 max-w-4xl mx-auto">
      <header className="mb-8">
        <Link href="/" className="text-2xl font-bold inline-block mb-4">
          Nurtique
        </Link>
        <form action="/search" method="get" className="w-full">
          <input
            type="search"
            name="q"
            defaultValue={q}
            required
            minLength={2}
            maxLength={100}
            className="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500"
          />
        </form>
      </header>

      {data === null ? (
        <p className="text-red-600">Search is temporarily unavailable. Please try again.</p>
      ) : data.results.length === 0 ? (
        <p className="text-gray-600">
          No matches for <span className="font-mono">{q}</span>.
        </p>
      ) : (
        <>
          <p className="text-sm text-gray-500 mb-4">
            {data.results.length} result{data.results.length === 1 ? '' : 's'} · matched by{' '}
            <span className="font-mono">{data.mode}</span>
          </p>
          <ul className="divide-y divide-gray-200">
            {data.results.map((p) => (
              <li key={p.id} className="py-4">
                <div className="font-medium">{p.title}</div>
                <div className="text-sm text-gray-600">
                  <span className="font-mono">{p.part_number}</span> · {p.brand_name} · quality{' '}
                  {p.data_quality_score}
                </div>
              </li>
            ))}
          </ul>
        </>
      )}
    </main>
  );
}
