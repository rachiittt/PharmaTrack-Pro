/** Brand mark: the pharmacy cross on a solid chemist-green square. */
export function BrandMark({ size = 32, className = '' }) {
  const icon = Math.round(size * 0.56);
  return (
    <span
      className={`brand-mark inline-flex shrink-0 items-center justify-center ${className}`}
      style={{ width: size, height: size, borderRadius: Math.round(size * 0.24) }}
      aria-hidden
    >
      <svg viewBox="0 0 24 24" width={icon} height={icon} fill="currentColor"><path d="M9.2 3.5h5.6v5.7h5.7v5.6h-5.7v5.7H9.2v-5.7H3.5V9.2h5.7z" /></svg>
    </span>
  );
}

/** Mark + wordmark. */
export function Logo({ size = 32, subtitle, className = '' }) {
  return (
    <span className={`inline-flex items-center gap-2.5 ${className}`}>
      <BrandMark size={size} />
      <span className="min-w-0 leading-tight">
        <span className="block text-[15px] font-semibold tracking-[-0.01em] text-ink">
          PharmaTrack <span className="font-normal text-ink-3">Pro</span>
        </span>
        {subtitle && <span className="block text-[11px] text-ink-3">{subtitle}</span>}
      </span>
    </span>
  );
}
