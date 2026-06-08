export default function HomePage() {
    return (
      <main className="min-h-screen flex flex-col items-center justify-center p-8">
        <h1 className="text-4xl font-bold mb-2">Nurtique</h1>
        <p className="text-lg text-gray-600 mb-8">
          Industrial pump seals + HVAC controls
        </p>
        <form action="/search" method="get" className="w-full max-w-xl">
          <input
            type="search"
            name="q"
            placeholder="Search part number..."
            required
            minLength={2}
            maxLength={100}
            className="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500"
          />
        </form>
      </main> 
    );
  }