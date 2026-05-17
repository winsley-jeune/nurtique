import { resolve } from 'node:path';
  import { Readable } from 'node:stream';
  import { pipeline } from 'node:stream/promises';
  import dotenv from 'dotenv';
  import pg from 'pg';
  import pgCopyStreams from 'pg-copy-streams';
 import XLSX from 'xlsx'
  
  const { Client } = pg;
  const { from: copyFrom } = pgCopyStreams;

  dotenv.config({ path: resolve(import.meta.dirname, '../../../.env') });
  
  const XLSX_PATH = resolve(import.meta.dirname, '../../../data/catalog-stage1.xlsx');
  const SHEET = 'Catalog';
  
  const COPY_SQL = `COPY staging_raw_skus
    (source, source_url, raw_brand, raw_part_number, raw_description,
     aftermarket_brand, aftermarket_part, category_hint, raw_payload)
    FROM STDIN WITH (FORMAT text)`;
  
  // Escape a value for the Postgres COPY text protocol.
  // Backslash must be escaped first; empty/null becomes \N (SQL NULL).
  function tx(v: unknown): string {
    if (v === null || v === undefined) return '\\N';
    const s = String(v).trim();
    if (s === '') return '\\N';
    return s
      .replace(/\\/g, '\\\\')
      .replace(/\t/g, '\\t')
      .replace(/\n/g, '\\n')
      .replace(/\r/g, '\\r');
  }

  async function run(): Promise<void> {
    console.log(`Reading ${XLSX_PATH}`);
    const wb = XLSX.readFile(XLSX_PATH);
    const ws = wb.Sheets[SHEET];
    if (!ws) throw new Error(`Sheet "${SHEET}" not found. Found: ${wb.SheetNames.join(', ')}`);
  
    const grid = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, blankrows: false });
    const dataRows = grid.slice(1);
    console.log(`${dataRows.length} data rows in sheet`);

    let imported = 0;
    let skipped = 0;

    function* lines(): Generator<string> {
      for (const r of dataRows) {
        const source    = String(r[0] ?? '').trim();
        const category  = String(r[1] ?? '').trim();
        const oemBrand  = String(r[2] ?? '').trim();
        const oemPart   = String(r[3] ?? '').trim();
        const aftBrand  = String(r[4] ?? '').trim();
        const aftPart   = String(r[5] ?? '').trim();
        const nameplate = String(r[6] ?? '').trim();
        const query     = String(r[7] ?? '').trim();
        const volume    = r[8] ?? '';
        const price     = r[9] ?? '';
        const status    = String(r[10] ?? '').trim();
  
        // Structural filter only — a row with no part number anywhere and no
        // brand is not a SKU. Quality filtering happens in the curation pipeline.
        if (oemPart === '' && aftPart === '' && oemBrand === '') {
          skipped++;
          continue;
        }

        const payload = JSON.stringify({
          search_query: query || null,
          monthly_search_volume: volume === '' ? null : volume,
          list_price_estimate: price === '' ? null : price,
          scraper_status: status || null,
        });
  
        imported++;
        yield `${[
          tx(source || 'unknown'),
          '\\N',
          tx(oemBrand),
          tx(oemPart),
          tx(nameplate),
          tx(aftBrand),
          tx(aftPart),
          tx(category),
          tx(payload),
        ].join('\t')}\n`;
      }
    }

    const client = new Client({ connectionString: process.env.DATABASE_URL });
    await client.connect();

    const pre = await client.query<{ count: number }>(
      'SELECT count(*)::int AS count FROM staging_raw_skus',
    );
    const existing = pre.rows[0]?.count ?? 0;
    if (existing > 0) {
      await client.end();
      throw new Error(
        `staging_raw_skus already has ${existing} rows. ` +
          'To re-import: TRUNCATE staging_raw_skus RESTART IDENTITY; then re-run.',
      );
    }
  
    console.log('Streaming COPY into staging_raw_skus ...');
    const t0 = Date.now(); 
    try {
      await pipeline(Readable.from(lines()), client.query(copyFrom(COPY_SQL)));
    } finally {
      await client.end();
    }
  
    const secs = ((Date.now() - t0) / 1000).toFixed(1);
    console.log(`Imported ${imported}, skipped ${skipped} (structural), in ${secs}s`);
  } 

  run().catch((err: unknown) => {
    console.error(err);
    process.exit(1);
  });