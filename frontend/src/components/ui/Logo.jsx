/** Brand mark: the pharmacy cross on the indigo→violet gradient. */
export function BrandMark({ size = 32, className = '' }) {
  const icon = Math.round(size * 0.56);
  return (
    <span
      className={`brand-mark inline-flex shrink-0 items-center justify-center ${className}`}
      style={{ width: size, height: size, borderRadius: Math.round(size * 0.28) }}
      aria-hidden
    >
      <svg viewBox="0 0 24 24" width={icon} height={icon} fill="currentColor"><path d="M9.2 3.5h5.6v5.7h5.7v5.6h-5.7v5.7H9.2v-5.7H3.5V9.2h5.7z" /></svg>
    </span>
  );
}

/** Mark + wordmark. `tone="light"` for dark backgrounds (sidebar, hero panels). */
export function Logo({ size = 32, tone = 'default', subtitle, className = '' }) {
  const name = tone === 'light' ? 'text-sidebar-ink-strong' : 'text-ink';
  const sub = tone === 'light' ? 'text-sidebar-ink/70' : 'text-ink-3';
  return (
    <span className={`inline-flex items-center gap-2.5 ${className}`}>
      <BrandMark size={size} />
      <span className="min-w-0 leading-tight">
        <span className={`block font-display text-[15px] font-bold tracking-[-0.01em] ${name}`}>
          PharmaTrack<span className="text-brand"> Pro</span>
        </span>
        {subtitle && <span className={`block text-[11px] ${sub}`}>{subtitle}</span>}
      </span>
    </span>
  );
}
