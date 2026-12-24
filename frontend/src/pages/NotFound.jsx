import { Link } from 'react-router-dom';
import { ArrowLeft, Compass } from 'lucide-react';

export default function NotFound() {
  return (
    <div className="flex min-h-[60vh] flex-col items-center justify-center px-6 text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-2xl border border-line bg-surface text-ink-3 shadow-card"><Compass size={24} aria-hidden /></span>
      <p className="mt-5 font-display text-[44px] font-extrabold leading-none tracking-[-0.04em] text-brand">404</p>
      <h1 className="mt-3 text-lg font-semibold text-ink">Page not found</h1>
      <p className="mt-1.5 max-w-sm text-sm text-ink-3">The link may be old, or the record may belong to another pharmacy.</p>
      <Link to="/" className="mt-6 inline-flex h-9 items-center gap-1.5 rounded-lg border border-line-strong bg-surface px-3.5 text-sm font-medium text-ink shadow-card hover:bg-surface-2">
        <ArrowLeft size={15} aria-hidden /> Go to the start page
      </Link>
    </div>
  );
}
