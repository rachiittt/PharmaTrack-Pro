import { Link } from 'react-router-dom';
import { ArrowLeft, ArrowDownRight, ArrowUpRight } from 'lucide-react';
import { daysUntil, expiryShort, relativeDays } from '../../lib/format';

export function PageHeader({ title, description, actions, back, meta }) {
  return (
    <div className="mb-5 flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
      <div className="min-w-0">
        {back && (
          <Link to={back.to} className="mb-1.5 inline-flex items-center gap-1 text-xs font-medium text-ink-3 hover:text-ink">
            <ArrowLeft size={13} aria-hidden /> {back.label}
          </Link>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <h1 className="text-[22px] font-bold leading-tight text-ink">{title}</h1>
          {meta}
        </div>
        {description && <p className="mt-1 text-sm text-ink-3">{description}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}

const CHIP = {
  danger: 'bg-danger-soft text-danger',
  warning: 'bg-warning-soft text-warning',
  caution: 'bg-caution-soft text-caution',
  info: 'bg-info-soft text-info',
};

/** Segmented control with optional counts — used for status filters. */
export function Segmented({ options, value, onChange, size = 'md', className = '' }) {
  return (
    <div role="tablist" className={`inline-flex max-w-full overflow-x-auto scroll-thin rounded-xl border border-line bg-surface-2 p-0.5 ${className}`}>
      {options.map((o) => {
        const active = o.value === value;
        return (
          <button
            key={o.value}
            role="tab"
            type="button"
            aria-selected={active}
            onClick={() => onChange(o.value)}
            className={`inline-flex items-center gap-1.5 whitespace-nowrap rounded-[10px] font-medium transition-colors
              ${size === 'sm' ? 'px-2.5 py-1 text-xs' : 'px-3 py-1.5 text-[13px]'}
              ${active ? 'bg-surface text-ink shadow-[0_1px_3px_rgb(0_0_0/0.12)]' : 'text-ink-3 hover:text-ink'}`}
          >
            {o.label}
            {o.count != null && (
              <span className={`num rounded px-1 text-[11px] ${o.count > 0 && o.tone ? CHIP[o.tone] : active ? 'bg-surface-3 text-ink-2' : 'text-ink-3'}`}>{o.count}</span>
            )}
          </button>
        );
      })}
    </div>
  );
}

/** Tiny trend line for KPI tiles. Decorative: the figure beside it carries the value. */
function Sparkline({ values, tone = 'primary' }) {
  const pts = (values || []).map(Number).filter(Number.isFinite);
  if (pts.length < 2) return null;
  const w = 96; const h = 28;
  const max = Math.max(...pts); const min = Math.min(...pts);
  const span = max - min || 1;
  const xy = pts.map((v, i) => [(i / (pts.length - 1)) * w, h - 2 - ((v - min) / span) * (h - 4)]);
  const line = xy.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(1)},${y.toFixed(1)}`).join(' ');
  const stroke = { primary: 'var(--primary)', danger: 'var(--danger)', warning: 'var(--warning)', success: 'var(--success)' }[tone] || 'var(--primary)';
  const id = `spark-${tone}`;
  return (
    <svg viewBox={`0 0 ${w} ${h}`} width={w} height={h} className="overflow-visible" aria-hidden>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor={stroke} stopOpacity="0.22" />
          <stop offset="100%" stopColor={stroke} stopOpacity="0" />
        </linearGradient>
      </defs>
      <path d={`${line} L${w},${h} L0,${h} Z`} fill={`url(#${id})`} />
      <path d={line} fill="none" stroke={stroke} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

/** KPI figure. `tone` colours the icon chip; `trend` is a % change; `spark` an optional series. */
export function Stat({ label, value, sub, tone, trend, to, icon: Icon, spark }) {
  const chip = {
    danger: 'bg-danger-soft text-danger',
    warning: 'bg-warning-soft text-warning',
    success: 'bg-success-soft text-success',
    primary: 'bg-primary-soft text-primary',
  }[tone] || 'bg-surface-2 text-ink-3';
  const body = (
    <div className={`group relative h-full overflow-hidden rounded-2xl border border-line bg-surface px-4 py-4 shadow-card
      ${to ? 'transition-[border-color,box-shadow] hover:border-line-strong hover:shadow-raise' : ''}`}>
      <div className="flex items-start justify-between gap-3">
        <span className="pt-0.5 text-[12.5px] font-medium text-ink-3">{label}</span>
        {Icon && (
          <span className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-xl ${chip}`}>
            <Icon size={16} aria-hidden />
          </span>
        )}
      </div>
      <div className="mt-1 flex items-end justify-between gap-3">
        <div className="min-w-0">
          <div className="text-[26px] font-semibold leading-none tracking-[-0.02em] text-ink num">{value}</div>
          <div className="mt-2 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-ink-3">
            {trend != null && Number.isFinite(trend) && (
              <span className={`inline-flex items-center gap-0.5 rounded-md px-1.5 py-0.5 font-semibold ${trend >= 0 ? 'bg-success-soft text-success' : 'bg-danger-soft text-danger'}`}>
                {trend >= 0 ? <ArrowUpRight size={12} aria-hidden /> : <ArrowDownRight size={12} aria-hidden />}
                {Math.abs(trend).toFixed(0)}%
              </span>
            )}
            <span className="min-w-0">{sub}</span>
          </div>
        </div>
        {spark && <div className="hidden shrink-0 pb-1 sm:block"><Sparkline values={spark} tone={tone} /></div>}
      </div>
      {to && <ArrowUpRight size={14} className="absolute bottom-3 right-3 text-ink-3 opacity-0 transition-opacity group-hover:opacity-100" aria-hidden />}
    </div>
  );
  return to ? <Link to={to} className="block h-full rounded-2xl">{body}</Link> : body;
}

/**
 * Expiry runway: how much shelf life a batch has left, on a one-year scale,
 * coloured by the pharmacy's own thresholds.
 */
export function ExpiryBar({ date, criticalDays = 30, warningDays = 90, compact = false }) {
  const days = daysUntil(date);
  if (days == null) return <span className="text-ink-3">—</span>;
  const tone = days < 0 ? 'danger' : days <= criticalDays ? 'danger' : days <= warningDays ? 'warning' : 'success';
  const pct = days < 0 ? 100 : Math.max(4, Math.min(100, (days / 365) * 100));
  const bar = { danger: 'bg-danger', warning: 'bg-warning', success: 'bg-success' }[tone];
  const text = { danger: 'text-danger', warning: 'text-warning', success: 'text-ink-2' }[tone];
  return (
    <div className={`flex items-center gap-2 ${compact ? '' : 'min-w-[150px]'}`} title={days < 0 ? `Expired ${-days} days ago` : `${days} days left`}>
      <span className={`code num w-[52px] shrink-0 ${text}`}>{expiryShort(date)}</span>
      {!compact && (
        <span className="relative h-1.5 w-16 shrink-0 overflow-hidden rounded-full bg-surface-3" aria-hidden>
          <span className={`absolute inset-y-0 left-0 rounded-full ${bar} ${days < 0 ? 'opacity-60' : ''}`} style={{ width: `${pct}%` }} />
        </span>
      )}
      <span className={`text-xs whitespace-nowrap ${days < 0 ? 'font-semibold text-danger' : 'text-ink-3'}`}>{days < 0 ? 'Expired' : relativeDays(days)}</span>
    </div>
  );
}

/** Sellable stock vs. minimum level. */
export function StockLevel({ qty, min, unit }) {
  const tone = qty === 0 ? 'text-danger' : qty <= min ? 'text-warning' : 'text-ink';
  const pct = min > 0 ? Math.min(100, (qty / (min * 3)) * 100) : 100;
  const bar = qty === 0 ? 'bg-danger' : qty <= min ? 'bg-warning' : 'bg-primary';
  return (
    <div className="flex items-center justify-end gap-2">
      <span className="relative hidden h-1.5 w-12 overflow-hidden rounded-full bg-surface-3 sm:block" aria-hidden>
        <span className={`absolute inset-y-0 left-0 ${bar}`} style={{ width: `${pct}%` }} />
      </span>
      <span className={`num font-medium ${tone}`}>{qty}</span>
      {unit && <span className="text-xs text-ink-3">{unit}</span>}
    </div>
  );
}

export function Kbd({ children }) {
  return <kbd className="rounded border border-line-strong bg-surface-2 px-1.5 py-0.5 font-mono text-[11px] text-ink-2">{children}</kbd>;
}
