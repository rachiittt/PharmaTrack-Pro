import { useRef, useState } from 'react';
import toast from 'react-hot-toast';
import { Download, FileSpreadsheet, FileUp, RotateCcw } from 'lucide-react';
import { useSession } from '../../context/SessionContext';
import { importCatalogue } from '../../services/inventory';
import { downloadCsv, mapImportRows, parseCsv } from '../../lib/csv';
import { number } from '../../lib/format';
import { Modal } from '../ui/Modal';
import { Button } from '../ui/Button';
import { InlineAlert } from '../ui/States';

const MAX_ROWS = 2000;
const MAX_BYTES = 5 * 1024 * 1024;

const TEMPLATE_COLUMNS = [
  'name', 'generic_name', 'manufacturer', 'barcode', 'category', 'schedule', 'hsn_code', 'gst_rate', 'unit', 'pack_size',
  'min_stock_level', 'rack_location', 'batch_no', 'mfg_date', 'expiry_date', 'quantity', 'purchase_price', 'selling_price', 'mrp',
];
// Example rows in the downloadable template, so staff can see the expected format.
const TEMPLATE_ROWS = [
  { name: 'Dolo 650', generic_name: 'Paracetamol 650 mg', manufacturer: 'Micro Labs', category: 'Tablet', schedule: 'OTC', hsn_code: '3004', gst_rate: 12, unit: 'strip', pack_size: 15, min_stock_level: 20, rack_location: 'A1', batch_no: 'DL2408', mfg_date: '2026-08-01', expiry_date: '2028-07-31', quantity: 50, purchase_price: 24.5, selling_price: 30.5, mrp: 30.5 },
  { name: 'Azee 500', generic_name: 'Azithromycin 500 mg', manufacturer: 'Cipla', category: 'Tablet', schedule: 'H', hsn_code: '3004', gst_rate: 12, unit: 'strip', pack_size: 3, min_stock_level: 10, rack_location: 'B2', batch_no: 'AZ5512', expiry_date: '09/2028', quantity: 20, purchase_price: 88, selling_price: 119.5, mrp: 119.5 },
  { name: 'Digene Gel Mint', generic_name: 'Antacid', manufacturer: 'Abbott', category: 'Syrup', schedule: 'OTC', hsn_code: '3004', gst_rate: 12, unit: 'bottle', pack_size: 1, min_stock_level: 5, rack_location: 'C4' },
];

/**
 * CSV onboarding: parse in the browser for a preview, then send the rows to
 * import_catalogue, which validates and writes everything in one transaction.
 */
export function ImportCatalogueModal({ open, onClose, onImported }) {
  const { pharmacy, branch } = useSession();
  const [file, setFile] = useState(null);
  const [parsed, setParsed] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  const inputRef = useRef(null);

  function reset() {
    setFile(null); setParsed(null); setError(null);
    if (inputRef.current) inputRef.current.value = '';
  }

  function close() {
    if (busy) return;
    reset();
    onClose();
  }

  async function choose(f) {
    reset();
    if (!f) return;
    if (!/\.csv$/i.test(f.name) && f.type !== 'text/csv') { setError('Choose a .csv file. In Excel or Google Sheets use File → Save as / Download → CSV.'); return; }
    if (f.size > MAX_BYTES) { setError('This file is larger than 5 MB. Split it into smaller files.'); return; }
    try {
      const result = mapImportRows(parseCsv(await f.text()));
      setFile(f);
      setParsed(result);
    } catch {
      setError('This file could not be read as CSV.');
    }
  }

  async function runImport() {
    setBusy(true); setError(null);
    try {
      const r = await importCatalogue(pharmacy.id, branch.id, parsed.rows);
      toast.success(`Imported ${number(r.rows)} rows: ${number(r.created)} new products, ${number(r.batches)} batches (${number(r.units)} units)`);
      reset();
      onImported?.(r);
      onClose();
    } catch (e) {
      setError(e.message);
    } finally {
      setBusy(false);
    }
  }

  const rows = parsed?.rows ?? [];
  const withStock = rows.filter((r) => r.batch_no || r.quantity || r.expiry_date).length;
  const tooMany = rows.length > MAX_ROWS;
  const blocked = !parsed || !rows.length || parsed.missingName || tooMany || !branch;

  return (
    <Modal open={open} onClose={close} size="lg" title="Import products from CSV"
      description="Add your whole catalogue — and opening stock — in one go."
      footer={(
        <>
          <Button variant="ghost" icon={Download} className="mr-auto"
            onClick={() => downloadCsv('pharmatrack-import-template.csv', TEMPLATE_ROWS, TEMPLATE_COLUMNS.map((c) => ({ label: c, value: c })))}>
            Template
          </Button>
          <Button variant="secondary" onClick={close} disabled={busy}>Cancel</Button>
          <Button icon={FileUp} onClick={runImport} loading={busy} disabled={blocked}>
            {rows.length ? `Import ${number(rows.length)} rows` : 'Import'}
          </Button>
        </>
      )}>
      <div className="space-y-4">
        {!branch && <InlineAlert tone="warning" title="Choose a branch first">Opening stock is added to a branch. Pick one in the top bar, then import.</InlineAlert>}

        <label
          className="flex cursor-pointer flex-col items-center justify-center gap-2 rounded-2xl border-2 border-dashed border-line-strong bg-surface-2/50 px-6 py-8 text-center transition-colors hover:border-primary hover:bg-primary-soft/30 focus-within:border-primary"
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => { e.preventDefault(); choose(e.dataTransfer.files?.[0]); }}
        >
          <span className="flex h-11 w-11 items-center justify-center rounded-xl bg-primary-soft text-primary"><FileSpreadsheet size={20} aria-hidden /></span>
          <span className="text-sm font-medium text-ink">{file ? file.name : 'Drop a CSV file here, or click to choose'}</span>
          <span className="text-xs text-ink-3">Up to {number(MAX_ROWS)} rows · 5 MB · from Excel, Google Sheets or your old billing software</span>
          <input ref={inputRef} type="file" accept=".csv,text/csv" className="sr-only" data-autofocus aria-label="Choose a CSV file" onChange={(e) => choose(e.target.files?.[0])} />
        </label>

        {error && <InlineAlert tone="danger" title="Nothing was imported">{error}</InlineAlert>}

        {parsed && (
          <>
            {parsed.missingName && <InlineAlert tone="danger" title="No product name column">Add a column called <span className="code">name</span> (or Product / Item / Medicine).</InlineAlert>}
            {tooMany && <InlineAlert tone="danger" title="Too many rows">This file has {number(rows.length)} rows. Import at most {number(MAX_ROWS)} at a time.</InlineAlert>}
            {parsed.unknown.length > 0 && <InlineAlert tone="info" title="Some columns will be ignored">{parsed.unknown.join(', ')}</InlineAlert>}
            {!parsed.missingName && rows.length > 0 && (
              <div className="flex flex-wrap items-center gap-x-6 gap-y-1 text-sm" role="status">
                <span><span className="font-semibold text-ink num">{number(rows.length)}</span> <span className="text-ink-3">products</span></span>
                <span><span className="font-semibold text-ink num">{number(withStock)}</span> <span className="text-ink-3">with opening stock{branch ? ` → ${branch.name}` : ''}</span></span>
                <button type="button" onClick={reset} className="ml-auto inline-flex items-center gap-1 text-xs font-medium text-ink-3 hover:text-ink"><RotateCcw size={13} aria-hidden /> Choose another file</button>
              </div>
            )}
            {rows.length > 0 && (
              <div className="overflow-x-auto rounded-xl border border-line">
                <table className="w-full text-sm">
                  <thead className="bg-surface-2/70 text-[11px] uppercase tracking-[0.06em] text-ink-3">
                    <tr>
                      <th className="px-3 py-2 text-left">#</th><th className="px-3 py-2 text-left">Product</th><th className="px-3 py-2 text-left">Batch</th>
                      <th className="px-3 py-2 text-left">Expiry</th><th className="px-3 py-2 text-right">Qty</th><th className="px-3 py-2 text-right">MRP</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rows.slice(0, 8).map((r, i) => (
                      <tr key={`${i}-${r.name ?? ''}`} className="border-t border-line/70">
                        <td className="px-3 py-2 text-ink-3 num">{i + 1}</td>
                        <td className="px-3 py-2"><div className="font-medium text-ink">{r.name || <span className="text-danger">missing</span>}</div><div className="text-xs text-ink-3">{r.generic_name}</div></td>
                        <td className="px-3 py-2 code text-ink-2">{r.batch_no || '—'}</td>
                        <td className="px-3 py-2 code text-ink-2">{r.expiry_date || '—'}</td>
                        <td className="px-3 py-2 text-right num">{r.quantity || '—'}</td>
                        <td className="px-3 py-2 text-right num">{r.mrp || '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                {rows.length > 8 && <p className="border-t border-line px-3 py-2 text-xs text-ink-3">…and {number(rows.length - 8)} more rows</p>}
              </div>
            )}
          </>
        )}

        <details className="rounded-xl border border-line bg-surface-2/40 px-4 py-3 text-sm text-ink-2">
          <summary className="cursor-pointer font-medium text-ink">How the import works</summary>
          <ul className="mt-2 list-disc space-y-1 pl-5 text-[13px]">
            <li>Products already in your catalogue (same barcode or name) are reused, never overwritten.</li>
            <li>Rows with <span className="code">batch_no</span>, <span className="code">expiry_date</span>, <span className="code">quantity</span> and <span className="code">mrp</span> add opening stock to the current branch, recorded in the stock ledger.</li>
            <li>Dates can be <span className="code">2028-07-31</span>, <span className="code">31/07/2028</span> or pack-style <span className="code">07/2028</span>.</li>
            <li>If any row has a problem, nothing is imported and you’ll see which row to fix.</li>
          </ul>
        </details>
      </div>
    </Modal>
  );
}
