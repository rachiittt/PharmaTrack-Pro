import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { Area, AreaChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import {
  AlertTriangle, ArrowRight, Boxes, ClipboardList, FileUp, IndianRupee, PackageMinus, PackageX, Plus, ShoppingCart, TrendingUp, Truck, Wallet,
} from 'lucide-react';
import { useSession } from '../context/SessionContext';
import { useAsync } from '../hooks/useAsync';
import { dashboardSummary } from '../services/insights';
import { money, moneyCompact, number, pctChange, dateTime, date } from '../lib/format';
import { Button } from '../components/ui/Button';
import { Panel } from '../components/ui/Panel';
import { PageHeader, Segmented, Stat } from '../components/ui/Misc';
import { EmptyState, ErrorState, Skeleton } from '../components/ui/States';
import { SaleStatusBadge } from '../components/ui/Badge';

const PERIODS = [{ value: 7, label: '7 days' }, { value: 30, label: '30 days' }, { value: 90, label: '90 days' }];
const METHOD = { cash: 'Cash', upi: 'UPI', card: 'Card', credit: 'Credit' };
/* Colour follows the payment method, never its rank (validated categorical slots). */
const METHOD_COLOR = { cash: 'var(--chart-1)', upi: 'var(--chart-2)', card: 'var(--chart-3)', credit: 'var(--chart-4)' };

function TrendTooltip({ active, payload }) {
  if (!active || !payload?.length) return null;
  const p = payload[0].payload;
  return (
    <div className="rounded-xl border border-line bg-surface px-3 py-2 text-xs shadow-pop">
      <div className="font-medium text-ink">{date(p.date, { weekday: 'short', day: '2-digit', month: 'short' })}</div>
      <div className="num text-ink-2">{money(p.revenue)} · {p.bills} bills</div>
    </div>
  );
}

export default function Dashboard() {
  const { pharmacy, branch, profile, can } = useSession();
  const navigate = useNavigate();
  const [days, setDays] = useState(30);
  const { data: d, error, loading, reload } = useAsync(() => dashboardSummary(pharmacy.id, branch?.id ?? null, days), [pharmacy.id, branch?.id, days]);

  const hour = new Date().getHours();
  const greeting = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
  const today = new Date().toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long' });
  const header = (
    <PageHeader
      title={`${greeting}${profile?.full_name ? `, ${profile.full_name.split(' ')[0]}` : ''}`}
      description={<><span className="font-medium text-ink-2">{today}</span> · {pharmacy.name}{branch ? ` · ${branch.name}` : ''}</>}
      actions={(
        <>
          {can('purchases.create') && <Button variant="secondary" icon={ClipboardList} onClick={() => navigate('/purchases/new')}>Receive stock</Button>}
          <Button icon={ShoppingCart} onClick={() => navigate('/pos')}>New bill</Button>
        </>
      )}
    />
  );

  if (error) return <>{header}<ErrorState error={error} onRetry={reload} /></>;
  if (!d) {
    return (
      <>{header}
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="h-[118px] rounded-2xl" />)}</div>
        <div className="mt-3 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="h-[104px] rounded-2xl" />)}</div>
        <Skeleton className="mt-4 h-[340px] rounded-2xl" />
      </>
    );
  }

  const s = d.stock;
  const emptyCatalogue = s.products === 0;
  const trend = pctChange(d.period.revenue, d.period.previous_revenue);
  const margin = Number(d.period.revenue) > 0 ? (Number(d.period.gross_profit) / Number(d.period.revenue)) * 100 : null;
  const peak = Math.max(...d.trend.map((t) => Number(t.revenue)), 0);
  const best = d.trend.reduce((a, t) => (Number(t.revenue) > Number(a?.revenue ?? -1) ? t : a), null);
  const avgPerDay = d.trend.length ? Number(d.period.revenue) / d.trend.length : 0;
  const avgBill = Number(d.period.bills) ? Number(d.period.revenue) / Number(d.period.bills) : 0;
  const spark = d.trend.slice(-14).map((t) => Number(t.revenue));
  const mixTotal = d.payment_mix.reduce((a, x) => a + Number(x.amount), 0);
  const attention = Number(s.expired_batches) + Number(s.expiring_batches) + Number(s.out_of_stock);

  return (
    <>
      {header}

      {emptyCatalogue && (
        <Panel className="mb-5">
          <EmptyState icon={Boxes} title="Your inventory is empty" compact
            action={(
              <div className="flex flex-wrap justify-center gap-2">
                <Button icon={Plus} onClick={() => navigate('/inventory?new=1')}>Add your first product</Button>
                {can('inventory.edit') && <Button variant="secondary" icon={FileUp} onClick={() => navigate('/inventory?import=1')}>Import from CSV</Button>}
                <Button variant="secondary" onClick={() => navigate('/purchases/new')}>Enter a supplier invoice</Button>
              </div>
            )}>
            Figures on this page come from your own sales, purchases and stock. Add products one by one, or import your whole catalogue from a CSV file.
          </EmptyState>
        </Panel>
      )}

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <Stat label="Today's sales" value={moneyCompact(d.today.revenue)} sub={`${number(d.today.bills)} bills today`} tone="primary" icon={Wallet} spark={peak > 0 ? spark : null} />
        <Stat label={`Sales · last ${days} days`} value={moneyCompact(d.period.revenue)} trend={trend} icon={TrendingUp}
          sub={trend == null ? `${number(d.period.bills)} bills` : `vs previous ${days} days`} />
        <Stat label="Gross profit" value={moneyCompact(d.period.gross_profit)} icon={IndianRupee}
          tone={margin != null ? 'success' : undefined} sub={margin != null ? `${margin.toFixed(1)}% margin` : 'No sales yet'} />
        <Stat label="Stock value (cost)" value={moneyCompact(s.value_at_cost)} icon={Boxes} sub={`${number(s.products)} products · MRP ${moneyCompact(s.value_at_mrp)}`} />
      </div>

      {can('alerts.view') && (
        <>
          <div className="mb-2.5 mt-6 flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-sm font-semibold text-ink">Needs attention</h2>
            {attention === 0 && <span className="text-xs text-ink-3">Nothing expired, expiring or out of stock.</span>}
          </div>
          <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <Stat to="/alerts?tab=expired" label="Expired on shelf" value={number(s.expired_batches)} sub={`${money(s.expired_value)} at cost`} tone={s.expired_batches ? 'danger' : undefined} icon={PackageX} />
            <Stat to="/alerts?tab=expiring" label={`Expiring ≤ ${pharmacy.settings.expiry_warning_days} days`} value={number(s.expiring_batches)} sub={`${money(s.expiring_value)} at cost`} tone={s.expiring_batches ? 'warning' : undefined} icon={AlertTriangle} />
            <Stat to="/alerts?tab=low" label="Low / out of stock" value={`${number(s.low_stock)} / ${number(s.out_of_stock)}`} sub="below minimum level" tone={s.out_of_stock ? 'danger' : s.low_stock ? 'warning' : undefined} icon={PackageMinus} />
            <Stat to="/purchases?status=unpaid" label="Supplier payables" value={moneyCompact(d.payables)} sub="unpaid purchase invoices" icon={Truck} />
          </div>
        </>
      )}

      <div className="mt-4 grid gap-4 xl:grid-cols-3">
        <Panel className="xl:col-span-2" title="Sales trend" description="Net of returns and cancellations"
          actions={<Segmented size="sm" options={PERIODS} value={days} onChange={setDays} />}>
          {peak === 0 ? (
            <EmptyState compact title="No sales in this period">Completed bills will appear here as they happen.</EmptyState>
          ) : (
            <>
              <dl className="mb-4 grid grid-cols-3 gap-3 border-b border-line pb-4">
                <div className="min-w-0"><dt className="text-xs text-ink-3">Average per day</dt><dd className="mt-0.5 truncate text-[15px] font-semibold text-ink num">{moneyCompact(avgPerDay)}</dd></div>
                <div className="min-w-0"><dt className="text-xs text-ink-3">Average bill</dt><dd className="mt-0.5 truncate text-[15px] font-semibold text-ink num">{money(avgBill)}</dd></div>
                <div className="min-w-0">
                  <dt className="text-xs text-ink-3">Best day</dt>
                  <dd className="mt-0.5 truncate text-[15px] font-semibold text-ink num">
                    {best ? date(best.date, { day: '2-digit', month: 'short' }) : '—'}
                    <span className="ml-1.5 text-xs font-normal text-ink-3">{best ? moneyCompact(best.revenue) : ''}</span>
                  </dd>
                </div>
              </dl>
              <div className={`h-[250px] ${loading ? 'opacity-60' : ''}`}>
                <ResponsiveContainer width="100%" height="100%">
                  <AreaChart data={d.trend} margin={{ top: 8, right: 8, bottom: 0, left: 0 }}>
                    <defs>
                      <linearGradient id="rev" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="0%" stopColor="var(--primary)" stopOpacity={0.28} />
                        <stop offset="100%" stopColor="var(--primary)" stopOpacity={0} />
                      </linearGradient>
                    </defs>
                    <CartesianGrid stroke="var(--chart-grid)" vertical={false} />
                    <XAxis dataKey="date" tickFormatter={(v) => date(v, { day: '2-digit', month: 'short' })} tick={{ fill: 'var(--ink-3)', fontSize: 11 }} tickLine={false} axisLine={false} minTickGap={24} />
                    <YAxis tickFormatter={(v) => moneyCompact(v)} tick={{ fill: 'var(--ink-3)', fontSize: 11 }} tickLine={false} axisLine={false} width={56} />
                    <Tooltip content={<TrendTooltip />} cursor={{ stroke: 'var(--border-strong)' }} />
                    <Area type="monotone" dataKey="revenue" stroke="var(--primary)" strokeWidth={2} fill="url(#rev)"
                      activeDot={{ r: 4, stroke: 'var(--surface)', strokeWidth: 2, fill: 'var(--primary)' }} />
                  </AreaChart>
                </ResponsiveContainer>
              </div>
            </>
          )}
        </Panel>

        <Panel title="Top products" description={`By revenue, last ${days} days`} padded={false}>
          {d.top_products.length === 0 ? <EmptyState compact title="No sales yet" /> : (
            <ol className="divide-y divide-line">
              {d.top_products.map((p, i) => {
                const share = (Number(p.revenue) / Number(d.top_products[0].revenue)) * 100;
                return (
                  <li key={p.name} className="px-4 py-3 sm:px-5">
                    <div className="flex items-baseline justify-between gap-3 text-sm">
                      <span className="flex min-w-0 items-center gap-2.5">
                        <span className={`flex h-5 w-5 shrink-0 items-center justify-center rounded-md text-[10.5px] font-semibold num ${i === 0 ? 'bg-primary text-on-primary' : 'bg-surface-2 text-ink-3'}`}>{i + 1}</span>
                        <span className="truncate">{p.name}</span>
                      </span>
                      <span className="num font-medium">{money(p.revenue)}</span>
                    </div>
                    <div className="mt-1.5 flex items-center gap-2 pl-[30px]">
                      <span className="h-1.5 flex-1 overflow-hidden rounded-full bg-surface-3"><span className="block h-full rounded-full bg-primary/80" style={{ width: `${share}%` }} /></span>
                      <span className="text-[11px] text-ink-3 num">{number(p.units)} units</span>
                    </div>
                  </li>
                );
              })}
            </ol>
          )}
        </Panel>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-3">
        <Panel className="xl:col-span-2" title="Recent bills" padded={false}
          actions={<Link to="/sales" className="inline-flex items-center gap-1 text-xs font-medium text-primary hover:underline">All sales <ArrowRight size={13} aria-hidden /></Link>}>
          {d.recent_sales.length === 0 ? <EmptyState compact title="No bills yet" action={<Button size="sm" onClick={() => navigate('/pos')}>Open POS</Button>} /> : (
            <ul className="divide-y divide-line">
              {d.recent_sales.map((s2) => (
                <li key={s2.id}>
                  <Link to={`/sales/${s2.id}`} className="flex items-center gap-3 px-4 py-3 transition-colors hover:bg-primary-soft/40 sm:px-5">
                    <span className="code text-ink-2">{s2.invoice_no}</span>
                    <span className="hidden min-w-0 flex-1 truncate text-ink-3 sm:block">{s2.customer_name || 'Walk-in'}</span>
                    <span className="ml-auto hidden text-xs text-ink-3 sm:inline">{dateTime(s2.created_at)}</span>
                    <SaleStatusBadge status={s2.status} />
                    <span className="w-24 text-right num font-medium">{money(s2.total_amount)}</span>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </Panel>
        <Panel title="Payment mix" description={`Last ${days} days`}>
          {d.payment_mix.length === 0 ? <p className="text-sm text-ink-3">No payments yet.</p> : (
            <>
              <div className="flex h-3 gap-[2px] overflow-hidden rounded-full" aria-hidden>
                {d.payment_mix.map((m) => (
                  <span key={m.method} className="h-full"
                    style={{ width: `${mixTotal ? (Number(m.amount) / mixTotal) * 100 : 0}%`, background: METHOD_COLOR[m.method] ?? 'var(--ink-3)' }} />
                ))}
              </div>
              <ul className="mt-5 space-y-3">
                {d.payment_mix.map((m) => {
                  const pct = mixTotal ? (Number(m.amount) / mixTotal) * 100 : 0;
                  return (
                    <li key={m.method} className="flex items-center gap-3 text-sm">
                      <span className="h-2.5 w-2.5 shrink-0 rounded-[3px]" style={{ background: METHOD_COLOR[m.method] ?? 'var(--ink-3)' }} aria-hidden />
                      <span className="min-w-0 flex-1 text-ink">{METHOD[m.method] ?? m.method}<span className="ml-1.5 text-xs text-ink-3 num">{number(m.bills)} bills</span></span>
                      <span className="num font-medium text-ink">{money(m.amount)}</span>
                      <span className="w-10 text-right text-xs text-ink-3 num">{pct.toFixed(0)}%</span>
                    </li>
                  );
                })}
              </ul>
            </>
          )}
        </Panel>
      </div>
    </>
  );
}
