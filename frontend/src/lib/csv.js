const BOM = String.fromCharCode(0xfeff);

/** Build and download a CSV file in the browser (UTF-8 BOM so Excel shows ₹ correctly). */
export function downloadCsv(filename, rows, columns) {
  const escape = (v) => {
    if (v == null) return '';
    const s = String(v);
    // Guard against spreadsheet formula injection from product/customer names.
    const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
    return /[",\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
  };
  const header = columns.map((c) => escape(c.label)).join(',');
  const body = rows.map((r) => columns.map((c) => escape(typeof c.value === 'function' ? c.value(r) : r[c.value])).join(',')).join('\n');
  const blob = new Blob([`${BOM}${header}\n${body}`], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url; a.download = filename;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/**
 * Parse CSV text (RFC 4180: quoted fields, "" escapes, CRLF, UTF-8 BOM) into
 * an array of string arrays. Blank lines are dropped.
 */
export function parseCsv(text) {
  const src = String(text ?? '').replace(/^\uFEFF/, '');
  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  for (let i = 0; i < src.length; i += 1) {
    const ch = src[i];
    if (quoted) {
      if (ch === '"' && src[i + 1] === '"') { field += '"'; i += 1; }
      else if (ch === '"') quoted = false;
      else field += ch;
    } else if (ch === '"' && field === '') quoted = true;
    else if (ch === ',') { row.push(field); field = ''; }
    else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && src[i + 1] === '\n') i += 1;
      row.push(field); field = '';
      if (row.some((c) => c.trim() !== '')) rows.push(row);
      row = [];
    } else field += ch;
  }
  row.push(field);
  if (row.some((c) => c.trim() !== '')) rows.push(row);
  return rows;
}

/** Columns understood by public.import_catalogue, with the header spellings people use. */
export const IMPORT_COLUMNS = {
  name: ['name', 'product', 'product_name', 'item', 'item_name', 'medicine', 'brand'],
  generic_name: ['generic_name', 'generic', 'salt', 'molecule'],
  composition: ['composition', 'strength'],
  manufacturer: ['manufacturer', 'company', 'mfr', 'brand_owner'],
  barcode: ['barcode', 'ean', 'gtin', 'upc'],
  category: ['category', 'form', 'dosage_form', 'type'],
  schedule: ['schedule', 'drug_schedule'],
  hsn_code: ['hsn_code', 'hsn'],
  gst_rate: ['gst_rate', 'gst', 'gst_%', 'tax', 'tax_rate'],
  unit: ['unit', 'uom'],
  pack_size: ['pack_size', 'pack'],
  min_stock_level: ['min_stock_level', 'min_stock', 'reorder_level', 'minimum'],
  rack_location: ['rack_location', 'rack', 'location', 'shelf'],
  batch_no: ['batch_no', 'batch', 'batch_number', 'lot'],
  mfg_date: ['mfg_date', 'mfg', 'manufactured', 'manufacturing_date'],
  expiry_date: ['expiry_date', 'expiry', 'exp', 'exp_date', 'expiry_dt'],
  quantity: ['quantity', 'qty', 'stock', 'opening_stock', 'opening_qty'],
  purchase_price: ['purchase_price', 'cost', 'cost_price', 'rate', 'purchase_rate', 'ptr'],
  selling_price: ['selling_price', 'price', 'sale_price', 'selling_rate'],
  mrp: ['mrp'],
};

const ALIAS = Object.fromEntries(Object.entries(IMPORT_COLUMNS).flatMap(([key, names]) => names.map((n) => [n, key])));
const headerKey = (h) => ALIAS[String(h).trim().toLowerCase().replace(/[\s.-]+/g, '_').replace(/[()]/g, '')];
const pad = (n) => String(n).padStart(2, '0');

/**
 * Dates as written on Indian invoices and packs → YYYY-MM-DD:
 * 2027-08-31 · 31/08/2027 · 31-08-2027 · 08/2027 · 08/27 (month-only = last day of the month).
 * Anything else is returned unchanged, so the database reports it with the row number.
 */
export function normalizeDate(value) {
  const v = String(value ?? '').trim();
  if (!v) return '';
  if (/^\d{4}-\d{2}-\d{2}$/.test(v)) return v;
  let m = v.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/);
  if (m) return `${m[3]}-${pad(m[2])}-${pad(m[1])}`;
  m = v.match(/^(\d{1,2})[/.-](\d{2}|\d{4})$/);
  if (m) {
    const month = Number(m[1]);
    const year = m[2].length === 2 ? 2000 + Number(m[2]) : Number(m[2]);
    if (month < 1 || month > 12) return v;
    const last = new Date(Date.UTC(year, month, 0)).getUTCDate();
    return `${year}-${pad(month)}-${pad(last)}`;
  }
  return v;
}

/**
 * Turn parsed CSV rows (first row = header) into import_catalogue rows.
 * Returns { rows, unknown: [ignored headers], missingName: bool }.
 */
export function mapImportRows(table) {
  if (!table?.length) return { rows: [], unknown: [], missingName: true };
  const [header, ...body] = table;
  const keys = header.map(headerKey);
  const unknown = header.filter((h, i) => !keys[i] && String(h).trim() !== '');
  const rows = body.map((cells) => {
    const out = {};
    keys.forEach((k, i) => {
      if (!k) return;
      let v = String(cells[i] ?? '').trim();
      // Undo the leading apostrophe that CSV exports add to guard formulas.
      if (/^'[=+\-@]/.test(v)) v = v.slice(1);
      if (k === 'expiry_date' || k === 'mfg_date') v = normalizeDate(v);
      if (['gst_rate', 'quantity', 'purchase_price', 'selling_price', 'mrp'].includes(k)) v = v.replace(/[₹,%\s]/g, '');
      if (v !== '') out[k] = v;
    });
    return out;
  }).filter((r) => Object.keys(r).length > 0);
  return { rows, unknown, missingName: !keys.includes('name') };
}
