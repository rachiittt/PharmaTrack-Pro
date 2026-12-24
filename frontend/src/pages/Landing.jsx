import { Link } from 'react-router-dom';
import { ArrowRight, Moon, Sun } from 'lucide-react';
import { Logo } from '../components/ui/Logo';
import { FefoIllustration } from '../components/marketing/FefoIllustration';
import { useTheme } from '../hooks/useTheme';
import { ROLE_DESCRIPTIONS, ROLE_LABELS } from '../lib/roles';

const FEATURES = [
  ['Counter-speed billing', 'Scan a barcode or type two letters. The earliest-expiring batch is picked, GST splits itself, and F9 completes the bill.'],
  ['Stock by batch, not by guess', 'Every strip tracked by product, branch and batch — with MRP, cost, rack and expiry — instead of one blurry total.'],
  ['Supplier invoices in minutes', 'Receive purchases line by line, track what you owe each distributor, and reorder from real sales.'],
  ['Expiry you see coming', 'Expired, expiring, low, slow and dead stock surface on their own, using thresholds you set.'],
  ['GST-ready reports', 'Sales, profit and tax by slab for any period, with April–March numbering on every bill.'],
  ['Bring your catalogue', 'Import thousands of products and opening stock from a spreadsheet in one go — no retyping.'],
];

const STEPS = [
  ['Scan', 'A checksum-validated barcode match. A one-digit misread is rejected, never guessed.'],
  ['Pick by expiry', 'The earliest valid batch goes first. Expired stock cannot be sold.'],
  ['Price in the database', 'Totals, GST and the bill number are computed on the server, not trusted from the screen.'],
  ['Write the ledger', 'Every unit moved is recorded in an append-only stock ledger, with who did it.'],
];

const SECURITY = [
  ['Each pharmacy is sealed off', 'Row Level Security in Postgres refuses any read or write across pharmacies.'],
  ['Money moves only through checked functions', 'Sales, purchases, returns and adjustments run as database transactions.'],
  ['Retries never double-bill', 'A flaky connection can resend a bill safely; it is saved exactly once.'],
  ['Secrets stay on the server', 'The browser only ever holds a public key.'],
];

export default function Landing() {
  const [dark, toggleTheme] = useTheme();
  return (
    <div className="min-h-screen overflow-x-hidden bg-bg text-ink">
      <header className="sticky top-0 z-30 border-b border-line bg-bg/90 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-[1120px] items-center gap-4 px-4 sm:px-6">
          <Link to="/" className="rounded-lg" aria-label="PharmaTrack Pro home"><Logo size={28} /></Link>
          <nav className="ml-8 hidden items-center gap-7 text-sm text-ink-2 md:flex" aria-label="Sections">
            <a href="#features" className="hover:text-ink">Features</a>
            <a href="#how" className="hover:text-ink">How billing works</a>
            <a href="#security" className="hover:text-ink">Security</a>
          </nav>
          <div className="ml-auto flex items-center gap-1 sm:gap-2">
            <button type="button" onClick={toggleTheme} className="inline-flex h-9 w-9 items-center justify-center rounded-lg text-ink-3 hover:bg-surface-2 hover:text-ink"
              aria-label={dark ? 'Switch to light theme' : 'Switch to dark theme'}>
              {dark ? <Sun size={17} aria-hidden /> : <Moon size={17} aria-hidden />}
            </button>
            <Link to="/login" className="hidden h-9 items-center rounded-lg px-3 text-sm font-medium text-ink-2 hover:text-ink sm:inline-flex">Sign in</Link>
            <Link to="/signup" className="inline-flex h-9 items-center rounded-lg bg-primary px-4 text-sm font-medium text-on-primary transition-colors hover:bg-primary-hover">
              Start free
            </Link>
          </div>
        </div>
      </header>

      <main>
        {/* Hero */}
        <section className="mx-auto grid max-w-[1120px] items-center gap-12 px-4 pb-20 pt-14 sm:px-6 sm:pt-20 lg:grid-cols-[1.1fr_1fr] lg:gap-16 lg:pb-28">
          <div>
            <p className="flex items-center gap-3 text-sm font-medium text-primary-ink">
              <span className="h-px w-8 bg-primary" aria-hidden /> Pharmacy software for India
            </p>
            <h1 className="display mt-6 text-[44px] leading-[1.04] text-ink sm:text-[64px]">
              Every strip, every batch, <em className="text-primary">every expiry</em> — accounted for.
            </h1>
            <p className="mt-6 max-w-[520px] text-[17px] leading-relaxed text-ink-2">
              PharmaTrack Pro runs the counter, the stock room and the books of a medical shop:
              billing that picks the right batch, stock you can trust, supplier dues, expiry warnings and GST reports.
            </p>
            <div className="mt-9 flex flex-wrap items-center gap-x-6 gap-y-4">
              <Link to="/signup" className="inline-flex h-12 items-center gap-2 rounded-lg bg-primary px-6 text-[15px] font-semibold text-on-primary transition-colors hover:bg-primary-hover">
                Set up your pharmacy <ArrowRight size={17} aria-hidden />
              </Link>
              <Link to="/login" className="text-[15px] font-medium text-ink-2 underline decoration-line-strong underline-offset-4 hover:text-ink hover:decoration-ink">
                I already have an account
              </Link>
            </div>
            <dl className="mt-12 grid max-w-[520px] grid-cols-3 divide-x divide-line border-y border-line text-sm">
              {[['FEFO', 'billing'], ['GST', 'tax invoices'], ['Sch. H', 'prescriber record']].map(([k, v]) => (
                <div key={k} className="px-4 py-3 first:pl-0">
                  <dt className="font-semibold text-ink">{k}</dt>
                  <dd className="text-ink-3">{v}</dd>
                </div>
              ))}
            </dl>
          </div>
          <div className="rounded-2xl bg-primary-soft px-4 py-6 sm:px-10 sm:py-10">
            <FefoIllustration bill className="mx-auto w-full max-w-[440px]" />
          </div>
        </section>

        {/* Features: an editorial list, not a card grid */}
        <section id="features" className="scroll-mt-20 border-t border-line">
          <div className="mx-auto grid max-w-[1120px] gap-10 px-4 py-20 sm:px-6 lg:grid-cols-[360px_1fr] lg:gap-16 lg:py-24">
            <div className="lg:sticky lg:top-24 lg:self-start">
              <h2 className="display text-[34px] leading-tight text-ink sm:text-[40px]">From the supplier’s invoice to the customer’s bill.</h2>
              <p className="mt-4 text-[15px] leading-relaxed text-ink-2">Built for the counter: dense, keyboard-first and calm under pressure — on a phone, a tablet or the shop PC.</p>
            </div>
            <ol className="border-t border-line">
              {FEATURES.map(([title, body], i) => (
                <li key={title} className="grid gap-1 border-b border-line py-6 sm:grid-cols-[48px_220px_1fr] sm:gap-4">
                  <span className="code pt-0.5 text-xs text-primary">{String(i + 1).padStart(2, "0")}</span>
                  <h3 className="text-[16px] font-semibold text-ink">{title}</h3>
                  <p className="text-[15px] leading-relaxed text-ink-2">{body}</p>
                </li>
              ))}
            </ol>
          </div>
        </section>

        {/* How a bill flows */}
        <section id="how" className="scroll-mt-20 border-t border-line bg-surface">
          <div className="mx-auto max-w-[1120px] px-4 py-20 sm:px-6 lg:py-24">
            <h2 className="display max-w-2xl text-[34px] leading-tight text-ink sm:text-[40px]">Fast at the counter. Exact in the ledger.</h2>
            <ol className="mt-12 grid gap-8 md:grid-cols-4 md:gap-0">
              {STEPS.map(([title, body], i) => (
                <li key={title} className="md:border-l md:border-line md:px-6 md:first:border-l-0 md:first:pl-0">
                  <span className="display text-[40px] leading-none text-primary">{i + 1}</span>
                  <h3 className="mt-3 text-[15px] font-semibold text-ink">{title}</h3>
                  <p className="mt-1.5 text-sm leading-relaxed text-ink-2">{body}</p>
                </li>
              ))}
            </ol>
          </div>
        </section>

        {/* Security + roles */}
        <section id="security" className="scroll-mt-20 border-t border-line">
          <div className="mx-auto grid max-w-[1120px] gap-12 px-4 py-20 sm:px-6 lg:grid-cols-2 lg:gap-16 lg:py-24">
            <div>
              <h2 className="display text-[34px] leading-tight text-ink sm:text-[40px]">The database is the lock, not the screen.</h2>
              <p className="mt-4 text-[15px] leading-relaxed text-ink-2">
                Who can see a bill, change a price or cancel a sale is decided inside Postgres. A hand-crafted request gets
                exactly the same answer as the app.
              </p>
              <ul className="mt-8 border-t border-line">
                {SECURITY.map(([title, body]) => (
                  <li key={title} className="border-b border-line py-4">
                    <h3 className="text-sm font-semibold text-ink">{title}</h3>
                    <p className="mt-0.5 text-sm text-ink-3">{body}</p>
                  </li>
                ))}
              </ul>
            </div>
            <div className="self-start">
              <h3 className="text-sm font-semibold text-ink">Four roles, enforced in SQL</h3>
              <table className="mt-4 w-full border-t border-line text-left text-sm">
                <tbody>
                  <tr className="border-b border-line align-top">
                    <th scope="row" className="w-28 py-4 pr-4 font-semibold text-ink">{ROLE_LABELS.owner}</th>
                    <td className="py-4 leading-relaxed text-ink-2">Everything, including staff, branches and pharmacy settings.</td>
                  </tr>
                  {['manager', 'pharmacist', 'cashier'].map((r) => (
                    <tr key={r} className="border-b border-line align-top">
                      <th scope="row" className="w-28 py-4 pr-4 font-semibold text-ink">{ROLE_LABELS[r]}</th>
                      <td className="py-4 leading-relaxed text-ink-2">{ROLE_DESCRIPTIONS[r]}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </section>

        {/* CTA */}
        <section className="bg-forest text-on-forest">
          <div className="mx-auto flex max-w-[1120px] flex-col items-start justify-between gap-6 px-4 py-16 sm:px-6 md:flex-row md:items-center lg:py-20">
            <div>
              <h2 className="display text-[32px] leading-tight sm:text-[40px]">Open your pharmacy in under a minute.</h2>
              <p className="mt-2 text-[15px] text-on-forest-2">Create an account, name your store, and start billing. Invite staff when you’re ready.</p>
            </div>
            <Link to="/signup" className="inline-flex h-12 shrink-0 items-center gap-2 rounded-lg bg-on-forest px-6 text-[15px] font-semibold text-forest transition-opacity hover:opacity-90">
              Create your account <ArrowRight size={17} aria-hidden />
            </Link>
          </div>
        </section>
      </main>

      <footer className="border-t border-line">
        <div className="mx-auto flex max-w-[1120px] flex-col items-center justify-between gap-4 px-4 py-8 text-sm text-ink-3 sm:flex-row sm:px-6">
          <Logo size={22} />
          <nav className="flex flex-wrap items-center justify-center gap-x-6 gap-y-1" aria-label="Footer">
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
