import { Ban, Check, ScanLine } from 'lucide-react';

/*
 * Explains FEFO billing with a labelled example (not live data): batches are
 * listed by expiry, the expired one is blocked, the earliest valid one is billed.
 */
const ROWS = [
  { batch: 'B2309', exp: '11/2026', qty: 6, state: 'blocked' },
  { batch: 'B2402', exp: '04/2027', qty: 24, state: 'picked' },
  { batch: 'B2411', exp: '03/2028', qty: 60, state: 'next' },
];

export function FefoIllustration({ className = '' }) {
  return (
    <figure className={`relative ${className}`} aria-label="Example: how FEFO billing picks a batch">
      <div className="overflow-hidden rounded-2xl border border-line bg-surface shadow-pop">
        <div className="flex items-center gap-2 border-b border-line px-4 py-3">
          <span className="flex h-7 w-7 items-center justify-center rounded-lg bg-primary-soft text-primary"><ScanLine size={15} aria-hidden /></span>
          <div className="min-w-0 flex-1">
            <div className="truncate text-[13px] font-semibold text-ink">Paracetamol 650 mg</div>
            <div className="code text-[11px] text-ink-3">8901234567894 · strip of 15</div>
          </div>
          <span className="rounded-md bg-surface-3 px-1.5 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-ink-3">Example</span>
        </div>
        <ul className="divide-y divide-line">
          {ROWS.map((r) => (
            <li key={r.batch} className={`flex items-center gap-3 px-4 py-2.5 text-[13px] ${r.state === 'picked' ? 'bg-primary-soft/60' : ''}`}>
              <span className="code w-12 text-ink-2 sm:w-14">{r.batch}</span>
              <span className={`code num w-16 ${r.state === 'blocked' ? 'text-danger line-through decoration-danger/50' : 'text-ink-2'}`}>{r.exp}</span>
              <span className="num w-8 text-right text-ink-3 sm:w-10">{r.qty}</span>
              <span className="ml-auto">
                {r.state === 'blocked' && <span className="inline-flex items-center gap-1 rounded-md bg-danger-soft px-1.5 py-0.5 text-[11px] font-medium text-danger"><Ban size={11} aria-hidden />Expired<span className="hidden sm:inline">&nbsp;— never sold</span></span>}
                {r.state === 'picked' && <span className="inline-flex items-center gap-1 rounded-md bg-primary px-1.5 py-0.5 text-[11px] font-semibold text-on-primary"><Check size={11} aria-hidden />Billed first</span>}
                {r.state === 'next' && <span className="text-[11px] text-ink-3">Next in line</span>}
              </span>
            </li>
          ))}
        </ul>
        <div className="flex items-center justify-between gap-3 border-t border-line bg-surface-2/60 px-4 py-2.5 text-[11px] text-ink-3">
          <span>MRP incl. GST 12% · CGST 6% + SGST 6%</span>
          <span className="code">INV/2026-27/00042</span>
        </div>
      </div>
      <figcaption className="sr-only">Batches are sorted by expiry date. The expired batch is blocked and the earliest-expiring valid batch is billed first.</figcaption>
    </figure>
  );
}
