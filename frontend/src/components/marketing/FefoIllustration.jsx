import { Ban, Check, ScanLine } from 'lucide-react';

/*
 * Explains FEFO billing with an illustration (not live data): batches are
 * listed by expiry, the expired one is blocked, the earliest valid one is billed.
 */
const BILL = [
  ['Paracetamol 650 mg', '2 × 30.50', '61.00'],
  ['Azithromycin 500 mg', '1 × 119.50', '119.50'],
  ['ORS sachet', '4 × 21.00', '84.00'],
];

const ROWS = [
  { batch: 'B2309', exp: '11/2026', qty: 6, state: 'blocked' },
  { batch: 'B2402', exp: '04/2027', qty: 24, state: 'picked' },
  { batch: 'B2411', exp: '03/2028', qty: 60, state: 'next' },
];

export function FefoIllustration({ className = '', caption = true, bill = false }) {
  return (
    <figure className={className}>
      <div className="overflow-hidden rounded-xl border border-line bg-surface shadow-raise">
        <div className="flex items-center gap-3 border-b border-line px-4 py-3">
          <ScanLine size={16} className="shrink-0 text-ink-3" aria-hidden />
          <div className="min-w-0 flex-1">
            <div className="truncate text-[13px] font-semibold text-ink">Paracetamol 650 mg</div>
            <div className="code text-[11px] text-ink-3">8901234567894 · strip of 15</div>
          </div>
          <span className="text-[11px] text-ink-3">Batches by expiry</span>
        </div>
        <ul className="divide-y divide-line">
          {ROWS.map((r) => (
            <li key={r.batch} className={`flex items-center gap-3 px-4 py-2.5 text-[13px] ${r.state === 'picked' ? 'bg-primary-soft/70' : ''}`}>
              <span className="code w-12 text-ink-2 sm:w-14">{r.batch}</span>
              <span className={`code num w-16 ${r.state === 'blocked' ? 'text-danger line-through decoration-danger/50' : 'text-ink-2'}`}>{r.exp}</span>
              <span className="num w-8 text-right text-ink-3 sm:w-10">{r.qty}</span>
              <span className="ml-auto text-[12px]">
                {r.state === 'blocked' && <span className="inline-flex items-center gap-1 font-medium text-danger"><Ban size={12} aria-hidden />Expired<span className="hidden sm:inline">&nbsp;— can’t be sold</span></span>}
                {r.state === 'picked' && <span className="inline-flex items-center gap-1 font-semibold text-primary-ink"><Check size={13} aria-hidden />Billed first</span>}
                {r.state === 'next' && <span className="text-ink-3">Next</span>}
              </span>
            </li>
          ))}
        </ul>
        {bill ? (
          <div className="border-t border-line">
            <div className="flex items-center justify-between px-4 pb-1 pt-3 text-[11px] text-ink-3">
              <span>Bill</span><span className="code">INV/2026-27/00042</span>
            </div>
            <ul className="px-4 text-[13px]">
              {BILL.map(([name, qty, amt]) => (
                <li key={name} className="flex items-baseline gap-3 py-1.5">
                  <span className="min-w-0 flex-1 truncate text-ink">{name}</span>
                  <span className="num text-xs text-ink-3">{qty}</span>
                  <span className="num w-16 text-right text-ink">{amt}</span>
                </li>
              ))}
            </ul>
            <dl className="mx-4 mt-1 space-y-1 border-t border-dashed border-line-strong py-2.5 text-xs text-ink-3">
              <div className="flex justify-between"><dt>Taxable value</dt><dd className="num">236.16</dd></div>
              <div className="flex justify-between"><dt>CGST 6% + SGST 6%</dt><dd className="num">14.17 + 14.17</dd></div>
              <div className="flex justify-between"><dt>Round off</dt><dd className="num">+0.50</dd></div>
            </dl>
            <div className="flex items-center justify-between bg-forest px-4 py-3 text-on-forest">
              <span className="text-[12px] uppercase tracking-[0.12em] text-on-forest-2">To collect · UPI</span>
              <span className="num text-[22px] font-semibold tracking-[-0.01em]">₹265.00</span>
            </div>
          </div>
        ) : (
          <div className="flex items-center justify-between gap-3 border-t border-line bg-surface-2/70 px-4 py-2.5 text-[11px] text-ink-3">
            <span>MRP incl. GST 12% · CGST 6% + SGST 6%</span>
            <span className="code hidden sm:inline">INV/2026-27/00042</span>
          </div>
        )}
      </div>
      {caption && <figcaption className="mt-3 text-xs text-ink-3">Illustration — the earliest-expiring valid batch is billed first, expired stock is blocked, and GST is split on the bill.</figcaption>}
    </figure>
  );
}
