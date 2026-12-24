import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import toast from 'react-hot-toast';
import { AlertTriangle, ArrowLeft, DatabaseZap, LogOut, MailCheck, RefreshCw } from 'lucide-react';
import { supabase } from '../lib/supabase';
import { Button } from '../components/ui/Button';
import { Input } from '../components/ui/Field';
import { InlineAlert } from '../components/ui/States';
import { Logo } from '../components/ui/Logo';
import { FefoIllustration } from '../components/marketing/FefoIllustration';

/** Plain-language auth errors (Supabase returns technical ones for network failures). */
function authMessage(err) {
  const m = err?.message || '';
  if (/fetch|network|load failed/i.test(m) || err?.name === 'AuthRetryableFetchError') return 'Cannot reach the server. Check your internet connection and try again.';
  if (m === 'Invalid login credentials') return 'Email or password is incorrect.';
  if (/email not confirmed/i.test(m)) return 'Confirm your email address first — check your inbox for the link.';
  return m || 'Something went wrong. Please try again.';
}

function AuthLayout({ title, subtitle, children, footer }) {
  return (
    <div className="flex min-h-screen bg-bg">
      <div className="relative flex flex-1 flex-col px-4 py-6 sm:px-8">
        <div className="pointer-events-none absolute inset-x-0 top-0 h-72 bg-dotgrid [mask-image:linear-gradient(to_bottom,black,transparent)] lg:hidden" aria-hidden />
        <div className="relative flex items-center justify-between">
          <Link to="/" className="rounded-lg" aria-label="PharmaTrack Pro home"><Logo size={32} /></Link>
          <Link to="/" className="inline-flex items-center gap-1 text-xs font-medium text-ink-3 hover:text-ink"><ArrowLeft size={13} aria-hidden /> Home</Link>
        </div>
        <div className="relative flex flex-1 items-center justify-center py-10">
          <div className="w-full max-w-[400px]">
            <h1 className="text-[28px] font-bold leading-tight text-ink">{title}</h1>
            {subtitle && <p className="mt-2 text-sm leading-relaxed text-ink-3">{subtitle}</p>}
            <div className="mt-8">{children}</div>
            {footer && <div className="mt-6 text-sm text-ink-3">{footer}</div>}
          </div>
        </div>
        <div className="relative flex flex-wrap justify-center gap-x-4 gap-y-1 text-xs text-ink-3 lg:justify-start">
          <span>© {new Date().getFullYear()} PharmaTrack Pro</span>
          <Link to="/terms" className="hover:text-ink">Terms</Link>
          <Link to="/privacy" className="hover:text-ink">Privacy</Link>
        </div>
      </div>
      <aside className="relative hidden w-[48%] max-w-[700px] flex-col justify-between overflow-hidden bg-sidebar p-10 text-sidebar-ink lg:flex xl:p-14">
        <div className="pointer-events-none absolute -right-24 -top-24 h-[420px] w-[420px] rounded-full bg-[image:var(--brand-gradient)] opacity-45 blur-[110px]" aria-hidden />
        <div className="pointer-events-none absolute -bottom-32 -left-20 h-[360px] w-[360px] rounded-full bg-primary opacity-25 blur-[110px]" aria-hidden />
        <div className="pointer-events-none absolute inset-0 bg-dotgrid opacity-30" aria-hidden />
        <div className="relative inline-flex w-fit items-center gap-2 rounded-full border border-white/10 bg-white/[0.04] px-3 py-1 text-[11px] font-semibold uppercase tracking-[0.12em] text-sidebar-ink">
          <span className="h-1.5 w-1.5 rounded-full bg-success" aria-hidden /> For independent pharmacies & chains
        </div>
        <div className="relative">
          <p className="max-w-md font-display text-[34px] font-bold leading-[1.12] tracking-[-0.03em] text-sidebar-ink-strong">
            Every strip, every batch, every expiry — accounted for.
          </p>
          <div className="dark mt-10 max-w-[440px]"><FefoIllustration /></div>
        </div>
        <dl className="relative grid max-w-md grid-cols-3 gap-6 text-sm">
          {[['FEFO', 'billing from the earliest-expiring batch'], ['GST', 'tax invoices with CGST/SGST split'], ['Rx', 'prescriber recorded for Schedule H, H1 and X']].map(([k, v]) => (
            <div key={k}><dt className="code text-base font-semibold text-sidebar-ink-strong">{k}</dt><dd className="mt-1 text-xs leading-snug text-sidebar-ink/80">{v}</dd></div>
          ))}
        </dl>
      </aside>
    </div>
  );
}

export function LoginPage() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [mode, setMode] = useState('login'); // login | forgot | sent

  async function signIn(e) {
    e.preventDefault();
    setBusy(true); setError(null);
    const { error: err } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (err) setError(authMessage(err));
  }

  async function sendReset(e) {
    e.preventDefault();
    setBusy(true); setError(null);
    const { error: err } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo: `${window.location.origin}/reset-password` });
    setBusy(false);
    if (err) setError(authMessage(err)); else setMode('sent');
  }

  if (mode === 'sent') {
    return (
      <AuthLayout title="Check your email" subtitle={`If an account exists for ${email}, we've sent a link to reset the password.`}
        footer={<button type="button" className="font-medium text-primary hover:underline" onClick={() => setMode('login')}>Back to sign in</button>}>
        <span className="flex h-14 w-14 items-center justify-center rounded-2xl bg-primary-soft text-primary"><MailCheck size={26} aria-hidden /></span>
      </AuthLayout>
    );
  }

  return (
    <AuthLayout
      title={mode === 'forgot' ? 'Reset your password' : 'Sign in'}
      subtitle={mode === 'forgot' ? "We'll email you a reset link." : 'Welcome back. Sign in to your pharmacy.'}
      footer={mode === 'login'
        ? <>New to PharmaTrack? <Link to="/signup" className="font-medium text-primary hover:underline">Create an account</Link></>
        : <button type="button" className="font-medium text-primary hover:underline" onClick={() => setMode('login')}>Back to sign in</button>}
    >
      <form onSubmit={mode === 'forgot' ? sendReset : signIn} className="space-y-4">
        {error && <InlineAlert tone="danger">{error}</InlineAlert>}
        <Input label="Email" type="email" autoComplete="email" required value={email} onChange={(e) => setEmail(e.target.value)} />
        {mode === 'login' && (
          <div>
            <Input label="Password" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
            <button type="button" onClick={() => { setMode('forgot'); setError(null); }} className="mt-1.5 text-xs font-medium text-ink-3 hover:text-primary">Forgot password?</button>
          </div>
        )}
        <Button type="submit" size="lg" className="w-full" loading={busy}>{mode === 'forgot' ? 'Send reset link' : 'Sign in'}</Button>
      </form>
    </AuthLayout>
  );
}

export function SignupPage() {
  const [form, setForm] = useState({ full_name: '', email: '', phone: '', password: '' });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [confirmSent, setConfirmSent] = useState(false);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });

  async function submit(e) {
    e.preventDefault();
    if (form.password.length < 8) { setError('Use at least 8 characters for the password.'); return; }
    setBusy(true); setError(null);
    const { data, error: err } = await supabase.auth.signUp({
      email: form.email.trim(),
      password: form.password,
      options: { data: { full_name: form.full_name.trim(), phone: form.phone.trim() || null }, emailRedirectTo: `${window.location.origin}/` },
    });
    setBusy(false);
    if (err) { setError(authMessage(err)); return; }
    if (!data.session) setConfirmSent(true);
    else toast.success('Account created');
  }

  if (confirmSent) {
    return (
      <AuthLayout title="Confirm your email" subtitle={`We sent a confirmation link to ${form.email}. Open it to finish creating your account.`}
        footer={<Link to="/login" className="font-medium text-primary hover:underline">Back to sign in</Link>}>
        <span className="flex h-14 w-14 items-center justify-center rounded-2xl bg-primary-soft text-primary"><MailCheck size={26} aria-hidden /></span>
      </AuthLayout>
    );
  }

  return (
    <AuthLayout title="Create your account" subtitle="You'll set up your pharmacy next. Staff are invited by the owner."
      footer={<>Already have an account? <Link to="/login" className="font-medium text-primary hover:underline">Sign in</Link></>}>
      <form onSubmit={submit} className="space-y-4">
        {error && <InlineAlert tone="danger">{error}</InlineAlert>}
        <Input label="Your name" required autoComplete="name" value={form.full_name} onChange={set('full_name')} />
        <Input label="Email" type="email" required autoComplete="email" value={form.email} onChange={set('email')} />
        <Input label="Mobile" type="tel" autoComplete="tel" value={form.phone} onChange={set('phone')} placeholder="+91" />
        <Input label="Password" type="password" required autoComplete="new-password" minLength={8} value={form.password} onChange={set('password')} hint="At least 8 characters" />
        <Button type="submit" size="lg" className="w-full" loading={busy}>Create account</Button>
        <p className="text-center text-xs text-ink-3">By creating an account you agree to the <Link to="/terms" className="font-medium text-ink-2 underline-offset-2 hover:underline">Terms</Link> and <Link to="/privacy" className="font-medium text-ink-2 underline-offset-2 hover:underline">Privacy Policy</Link>.</p>
      </form>
    </AuthLayout>
  );
}

export function ResetPasswordPage() {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const navigate = useNavigate();

  async function submit(e) {
    e.preventDefault();
    if (password.length < 8) { setError('Use at least 8 characters.'); return; }
    setBusy(true); setError(null);
    const { error: err } = await supabase.auth.updateUser({ password });
    setBusy(false);
    if (err) { setError(/session/i.test(err.message) ? 'This reset link has expired. Request a new one from the sign-in page.' : authMessage(err)); return; }
    toast.success('Password updated');
    navigate('/');
  }

  return (
    <AuthLayout title="Choose a new password">
      <form onSubmit={submit} className="space-y-4">
        {error && <InlineAlert tone="danger">{error}</InlineAlert>}
        <Input label="New password" type="password" required autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        <Button type="submit" size="lg" className="w-full" loading={busy}>Update password</Button>
      </form>
    </AuthLayout>
  );
}

/** Shown when the frontend has no Supabase project configured — no fake data fallback. */
export function SetupRequired() {
  return (
    <AuthLayout title="Connect a Supabase project" subtitle="PharmaTrack stores every record in your Supabase database. It isn't configured yet.">
      <ol className="list-decimal space-y-3 pl-5 text-sm text-ink-2">
        <li>Create a project at supabase.com and run the migrations in <span className="code">supabase/migrations</span>.</li>
        <li>Copy <span className="code">frontend/.env.example</span> to <span className="code">frontend/.env.local</span> and set
          <span className="code"> VITE_SUPABASE_URL</span> and <span className="code">VITE_SUPABASE_ANON_KEY</span>.</li>
        <li>Restart <span className="code">npm run dev</span>.</li>
      </ol>
      <p className="mt-5 text-xs text-ink-3">Full steps are in the README under “Supabase configuration”.</p>
    </AuthLayout>
  );
}

/**
 * Shown when the user is signed in but their account can't be loaded.
 * Explains what happened, offers the fix, and always lets them retry or sign out.
 */
export function AccountProblem({ error, onRetry, onSignOut, email }) {
  const [busy, setBusy] = useState(false);
  const setup = error?.code === 'DB_SETUP';

  async function retry() {
    setBusy(true);
    try { await onRetry(); } finally { setBusy(false); }
  }

  return (
    <AuthLayout
      title={setup ? 'The database needs setting up' : 'We couldn’t open your account'}
      subtitle={email ? `Signed in as ${email}` : undefined}
    >
      <div className="space-y-5">
        <div className="flex items-start gap-3 rounded-xl border border-line bg-surface p-4">
          <div className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-lg ${setup ? 'bg-warning-soft text-warning' : 'bg-danger-soft text-danger'}`}>
            {setup ? <DatabaseZap size={18} aria-hidden /> : <AlertTriangle size={18} aria-hidden />}
          </div>
          <div className="min-w-0 text-sm">
            <p className="font-medium text-ink">{setup ? 'Some PharmaTrack tables or functions are missing.' : 'Something went wrong while loading your profile.'}</p>
            <p className="mt-1 text-ink-3">{error?.message || 'Unexpected error.'}</p>
          </div>
        </div>

        {setup && (
          <ol className="list-decimal space-y-2 pl-5 text-sm text-ink-2">
            <li>Open your Supabase project → <strong>SQL Editor</strong> → <strong>New query</strong>.</li>
            <li>Paste the contents of <span className="code">supabase/setup-all.sql</span> (first-time setup), or the newest file in <span className="code">supabase/migrations</span> if you already ran it, and press <strong>Run</strong>.</li>
            <li>Come back here and press <strong>Try again</strong>.</li>
          </ol>
        )}

        <div className="flex flex-col gap-2 sm:flex-row">
          <Button size="lg" icon={RefreshCw} className="flex-1" loading={busy} onClick={retry}>Try again</Button>
          <Button size="lg" variant="secondary" icon={LogOut} className="flex-1" onClick={onSignOut}>Sign out</Button>
        </div>
      </div>
    </AuthLayout>
  );
}
