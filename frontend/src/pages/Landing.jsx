import { Link } from 'react-router-dom';
import {
  ArrowRight, BellRing, Boxes, Check, ClipboardList, Database, FileText, Fingerprint, KeyRound, Layers,
  Lock, Moon, Receipt, RefreshCcw, ScanLine, ShieldCheck, Sparkles, Sun, Users,
} from 'lucide-react';
import { Logo } from '../components/ui/Logo';
import { FefoIllustration } from '../components/marketing/FefoIllustration';
import { useTheme } from '../hooks/useTheme';
import { ROLE_DESCRIPTIONS, ROLE_LABELS } from '../lib/roles';

const FEATURES = [
  { icon: ScanLine, title: 'Counter-speed billing', body: 'Scan a barcode or type two letters. FEFO picks the batch, GST splits itself, and F9 completes the bill.' },
  { icon: Boxes, title: 'Batch-level inventory', body: 'Every strip tracked by product, branch and batch with MRP, cost, rack and expiry — never a single blurry total.' },
  { icon: ClipboardList, title: 'Supplier invoices in minutes', body: 'Receive purchases line by line, track payables and part payments, and reorder from real sales velocity.' },
  { icon: BellRing, title: 'Expiry you see coming', body: 'Expired, expiring, low, slow and dead stock surface on their own, using thresholds you set per pharmacy.' },
  { icon: FileText, title: 'GST-ready reports', body: 'Sales, profit and tax by slab for any period, with April–March financial-year numbering on every document.' },
  { icon: Sparkles, title: 'An assistant that can’t touch stock', body: 'Ask “what expires this month?” in plain words. The AI reads through read-only tools — it never edits a record.' },
];

const STEPS = [
  { icon: ScanLine, title: 'Scan', body: 'Checksummed barcode match — a one-digit misread is rejected, not guessed.' },
  { icon: Layers, title: 'Pick by expiry', body: 'Earliest valid batch first; expired stock can never be sold.' },
  { icon: Receipt, title: 'Price in the database', body: 'Totals, GST and invoice numbers are computed in SQL, not trusted from the browser.' },
  { icon: Database, title: 'Write the ledger', body: 'Every unit moved lands in an append-only stock ledger with an audit row.' },
];

const SECURITY = [
  { icon: Lock, title: 'Row Level Security on every table', body: 'Each pharmacy is a tenant. Postgres itself refuses cross-tenant reads and writes.' },
  { icon: KeyRound, title: 'Money moves only through RPCs', body: 'Sales, purchases, returns and adjustments run as checked database functions.' },
  { icon: RefreshCcw, title: 'Idempotent billing', body: 'A flaky network can retry a bill without ever charging the customer twice.' },
  { icon: Fingerprint, title: 'Secrets stay on the server', body: 'The browser holds only a public key. Service and AI keys never leave the backend.' },
];

const STACK = ['React 19', 'Vite', 'Tailwind CSS 4', 'Supabase', 'PostgreSQL RLS', 'Node · Express', 'Claude'];

export default function Landing() {
  const [dark, toggleTheme] = useTheme();
  return (
    <div className="min-h-screen overflow-x-hidden bg-bg text-ink">
      <header className="sticky top-0 z-30 border-b border-line/70 bg-bg/75 backdrop-blur-xl">
        <div className="mx-auto flex h-16 max-w-[1180px] items-center gap-4 px-4 sm:px-6">
          <Link to="/" className="rounded-lg" aria-label="PharmaTrack Pro home"><Logo size={30} /></Link>
          <nav className="ml-6 hidden items-center gap-6 text-sm text-ink-2 md:flex" aria-label="Sections">
            <a href="#features" className="hover:text-ink">Features</a>
            <a href="#how" className="hover:text-ink">How billing works</a>
            <a href="#security" className="hover:text-ink">Security</a>
          </nav>
          <div className="ml-auto flex items-center gap-1.5 sm:gap-2">
            <button type="button" onClick={toggleTheme} className="inline-flex h-9 w-9 items-center justify-center rounded-xl text-ink-2 hover:bg-surface-2"
              aria-label={dark ? 'Switch to light theme' : 'Switch to dark theme'}>
              {dark ? <Sun size={17} aria-hidden /> : <Moon size={17} aria-hidden />}
            </button>
            <Link to="/login" className="hidden h-9 items-center rounded-xl px-3 text-sm font-medium text-ink-2 hover:bg-surface-2 hover:text-ink sm:inline-flex">Sign in</Link>
            <Link to="/signup" className="inline-flex h-9 items-center gap-1.5 rounded-xl bg-primary px-3.5 text-sm font-medium text-on-primary shadow-[inset_0_1px_0_rgb(255_255_255/0.14)] transition-colors hover:bg-primary-hover">
              Get started <ArrowRight size={15} aria-hidden />
            </Link>
          </div>
        </div>
      </header>

      <main>
        {/* Hero */}
        <section className="relative">
          <div className="pointer-events-none absolute inset-0 bg-dotgrid [mask-image:radial-gradient(ellipse_at_top,black_35%,transparent_75%)]" aria-hidden />
          <div className="pointer-events-none absolute -top-40 left-1/2 h-[520px] w-[900px] max-w-[200vw] -translate-x-1/2 rounded-full bg-[image:var(--brand-gradient)] opacity-[0.16] blur-[120px] dark:opacity-[0.22]" aria-hidden />
          <div className="relative mx-auto grid max-w-[1180px] items-center gap-14 px-4 pb-20 pt-12 sm:px-6 sm:pt-20 lg:grid-cols-[1.05fr_1fr] lg:pb-28">
            <div>
              <span className="inline-flex items-center gap-1.5 rounded-full border border-line bg-surface/80 px-3 py-1 text-xs font-medium text-ink-2 shadow-card backdrop-blur">
                <span className="h-1.5 w-1.5 rounded-full bg-success" aria-hidden /> Built for Indian medical shops & chains
              </span>
              <h1 className="mt-6 text-[38px] font-extrabold leading-[1.06] tracking-[-0.035em] text-ink sm:text-[56px]">
                Every strip, every batch, <span className="text-brand">every expiry</span> — accounted for.
              </h1>
              <p className="mt-5 max-w-[540px] text-[16px] leading-relaxed text-ink-2 sm:text-[17px]">
                PharmaTrack Pro runs the counter, the stock room and the books of a pharmacy: FEFO billing, batch-level
                inventory, supplier invoices, expiry alerts and GST reports — on a multi-tenant Postgres core where security
                is enforced by the database, not the screen.
              </p>
              <div className="mt-8 flex flex-wrap items-center gap-3">
                <Link to="/signup" className="inline-flex h-12 items-center gap-2 rounded-xl bg-primary px-5 text-[15px] font-semibold text-on-primary shadow-[0_10px_30px_-10px_rgb(79_70_229/0.7),inset_0_1px_0_rgb(255_255_255/0.16)] transition-colors hover:bg-primary-hover">
                  Set up your pharmacy <ArrowRight size={17} aria-hidden />
                </Link>
                <Link to="/login" className="inline-flex h-12 items-center rounded-xl border border-line-strong bg-surface px-5 text-[15px] font-semibold text-ink shadow-card transition-colors hover:bg-surface-2">
                  Sign in
                </Link>
              </div>
              <ul className="mt-8 grid max-w-[560px] gap-2 text-sm text-ink-2 sm:grid-cols-2">
                {['FEFO billing — expired stock can’t be sold', 'CGST/SGST tax invoices, MRP-inclusive', 'Schedule H, H1 and X prescriber capture', 'Owner, manager, pharmacist, cashier roles'].map((t) => (
                  <li key={t} className="flex items-start gap-2"><Check size={16} className="mt-0.5 shrink-0 text-success" aria-hidden />{t}</li>
                ))}
              </ul>
            </div>

            <div className="relative mx-auto w-full max-w-[520px] sm:mb-20">
              <div className="pointer-events-none absolute -inset-6 rounded-[32px] bg-[image:var(--brand-gradient)] opacity-[0.12] blur-2xl" aria-hidden />
              <div className="relative">
                <FefoIllustration />
                <div className="absolute -bottom-[92px] left-8 hidden w-[232px] rounded-2xl border border-line bg-surface p-3.5 shadow-pop sm:block">
                  <div className="flex items-center gap-2 text-[12px] font-semibold text-ink">
                    <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-warning-soft text-warning"><BellRing size={13} aria-hidden /></span>
                    Expiring within 90 days
                  </div>
                  <p className="mt-1.5 text-[11.5px] leading-snug text-ink-3">Raised automatically from your own thresholds, once per batch — no duplicates.</p>
                </div>
                <div className="absolute -right-3 -top-5 hidden rounded-2xl border border-line bg-surface px-3.5 py-2.5 shadow-pop sm:block">
                  <div className="flex items-center gap-2 text-[12px] font-semibold text-ink">
                    <ShieldCheck size={15} className="text-success" aria-hidden /> Priced by the database
                  </div>
                </div>
              </div>
            </div>
          </div>
        </section>

        <section className="border-y border-line bg-surface/60" aria-label="Built with">
          <div className="mx-auto flex max-w-[1180px] flex-wrap items-center justify-center gap-x-8 gap-y-3 px-4 py-5 text-[13px] font-medium text-ink-3 sm:px-6">
            <span className="eyebrow">Built with</span>
            {STACK.map((s) => <span key={s} className="whitespace-nowrap">{s}</span>)}
          </div>
        </section>

        {/* Features */}
        <section id="features" className="mx-auto max-w-[1180px] scroll-mt-20 px-4 py-20 sm:px-6 sm:py-24">
          <div className="max-w-2xl">
            <div className="eyebrow !text-primary">Everything a pharmacy runs on</div>
            <h2 className="mt-3 font-display text-[30px] font-bold leading-tight tracking-[-0.025em] text-ink sm:text-[38px]">One system from the supplier’s invoice to the customer’s bill.</h2>
            <p className="mt-4 text-[15px] leading-relaxed text-ink-2">Designed for counter staff: dense, keyboard-first and calm under pressure — on a phone, a tablet or the shop PC.</p>
          </div>
          <div className="mt-12 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {FEATURES.map((f) => (
              <div key={f.title} className="rounded-2xl border border-line bg-surface p-6 shadow-card transition-[border-color,box-shadow] hover:border-line-strong hover:shadow-raise">
                <span className="flex h-11 w-11 items-center justify-center rounded-xl border border-primary/15 bg-primary-soft text-primary">
                  <f.icon size={20} aria-hidden />
                </span>
                <h3 className="mt-5 text-[16px] font-semibold text-ink">{f.title}</h3>
                <p className="mt-2 text-sm leading-relaxed text-ink-2">{f.body}</p>
              </div>
            ))}
          </div>
        </section>

        {/* How billing works */}
        <section id="how" className="scroll-mt-20 border-y border-line bg-surface/60">
          <div className="mx-auto max-w-[1180px] px-4 py-20 sm:px-6 sm:py-24">
            <div className="max-w-2xl">
              <div className="eyebrow !text-primary">How a bill flows</div>
              <h2 className="mt-3 font-display text-[30px] font-bold leading-tight tracking-[-0.025em] text-ink sm:text-[38px]">Fast at the counter. Exact in the ledger.</h2>
            </div>
            <ol className="relative mt-12 grid gap-4 md:grid-cols-4">
              {STEPS.map((s, i) => (
                <li key={s.title} className="relative rounded-2xl border border-line bg-surface p-5 shadow-card">
                  <div className="flex items-center justify-between">
                    <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-[image:var(--brand-gradient)] text-white shadow-[0_8px_20px_-8px_rgb(99_102_241/0.7)]">
                      <s.icon size={18} aria-hidden />
                    </span>
                    <span className="code text-xs text-ink-3">0{i + 1}</span>
                  </div>
                  <h3 className="mt-4 text-[15px] font-semibold text-ink">{s.title}</h3>
                  <p className="mt-1.5 text-sm leading-relaxed text-ink-2">{s.body}</p>
                </li>
              ))}
            </ol>
          </div>
        </section>

        {/* Security + roles */}
        <section id="security" className="mx-auto max-w-[1180px] scroll-mt-20 px-4 py-20 sm:px-6 sm:py-24">
          <div className="grid gap-12 lg:grid-cols-[1fr_1.1fr]">
            <div>
              <div className="eyebrow !text-primary">Security by construction</div>
              <h2 className="mt-3 font-display text-[30px] font-bold leading-tight tracking-[-0.025em] text-ink sm:text-[38px]">The database is the security boundary.</h2>
              <p className="mt-4 text-[15px] leading-relaxed text-ink-2">
                The screen only hides buttons. Who can see a bill, change a price or cancel a sale is decided inside Postgres,
                so a hand-crafted API call gets exactly the same answer as the app.
              </p>
              <div className="mt-8 grid gap-6 sm:grid-cols-2">
                {SECURITY.map((s) => (
                  <div key={s.title}>
                    <s.icon size={18} className="text-primary" aria-hidden />
                    <h3 className="mt-2.5 text-sm font-semibold text-ink">{s.title}</h3>
                    <p className="mt-1 text-[13px] leading-relaxed text-ink-3">{s.body}</p>
                  </div>
                ))}
              </div>
            </div>
            <div className="self-start rounded-2xl border border-line bg-surface shadow-card">
              <div className="flex items-center gap-2 border-b border-line px-5 py-4">
                <Users size={16} className="text-ink-3" aria-hidden />
                <h3 className="text-sm font-semibold text-ink">Roles, enforced in SQL</h3>
              </div>
              <ul className="divide-y divide-line">
                <li className="flex flex-col gap-1 px-5 py-4 sm:flex-row sm:gap-4">
                  <span className="w-24 shrink-0 text-sm font-semibold text-ink">{ROLE_LABELS.owner}</span>
                  <span className="text-[13px] leading-relaxed text-ink-2">Everything, including staff, branches and pharmacy settings.</span>
                </li>
                {['manager', 'pharmacist', 'cashier'].map((r) => (
                  <li key={r} className="flex flex-col gap-1 px-5 py-4 sm:flex-row sm:gap-4">
                    <span className="w-24 shrink-0 text-sm font-semibold text-ink">{ROLE_LABELS[r]}</span>
                    <span className="text-[13px] leading-relaxed text-ink-2">{ROLE_DESCRIPTIONS[r]}</span>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </section>

        {/* CTA */}
        <section className="mx-auto max-w-[1180px] px-4 pb-20 sm:px-6 sm:pb-24">
          <div className="relative overflow-hidden rounded-3xl bg-sidebar px-6 py-14 text-center sm:px-12">
            <div className="pointer-events-none absolute -top-32 left-1/2 h-72 w-[640px] max-w-[160vw] -translate-x-1/2 rounded-full bg-[image:var(--brand-gradient)] opacity-40 blur-[90px]" aria-hidden />
            <div className="pointer-events-none absolute inset-0 bg-dotgrid opacity-40" aria-hidden />
            <div className="relative">
              <h2 className="font-display text-[28px] font-bold leading-tight tracking-[-0.025em] text-sidebar-ink-strong sm:text-[36px]">Open your pharmacy in under a minute.</h2>
              <p className="mx-auto mt-3 max-w-xl text-[15px] text-sidebar-ink">Create an account, name your store and first branch, and start billing. Invite staff when you’re ready.</p>
              <div className="mt-8 flex flex-wrap justify-center gap-3">
                <Link to="/signup" className="inline-flex h-12 items-center gap-2 rounded-xl bg-white px-5 text-[15px] font-semibold text-sidebar transition-colors hover:bg-white/90">
                  Create your account <ArrowRight size={17} aria-hidden />
                </Link>
                <Link to="/login" className="inline-flex h-12 items-center rounded-xl border border-white/15 px-5 text-[15px] font-semibold text-sidebar-ink-strong transition-colors hover:bg-white/5">Sign in</Link>
              </div>
            </div>
          </div>
        </section>
      </main>

      <footer className="border-t border-line">
        <div className="mx-auto flex max-w-[1180px] flex-col items-center justify-between gap-3 px-4 py-6 text-xs text-ink-3 sm:flex-row sm:px-6">
          <Logo size={22} />
          <nav className="flex flex-wrap items-center justify-center gap-x-5 gap-y-1" aria-label="Footer">
            <Link to="/terms" className="hover:text-ink">Terms</Link>
            <Link to="/privacy" className="hover:text-ink">Privacy</Link>
            <Link to="/login" className="hover:text-ink">Sign in</Link>
            <span>© {new Date().getFullYear()} PharmaTrack Pro</span>
          </nav>
        </div>
      </footer>
    </div>
  );
}
