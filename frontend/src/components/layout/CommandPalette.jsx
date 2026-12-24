import { useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { useNavigate } from 'react-router-dom';
import { ClipboardList, CornerDownLeft, FileUp, Loader2, Moon, Package, PackagePlus, Search, ShoppingCart, Sun } from 'lucide-react';
import { useSession } from '../../context/SessionContext';
import { useDebounced } from '../../hooks/useAsync';
import { listProductOptions } from '../../services/inventory';
import { NAV, isMac } from './nav';
import { Kbd } from '../ui/Misc';

/**
 * ⌘K / Ctrl+K palette: jump to any screen the role can open, run common
 * actions, and find a product by name or barcode. Products come from the
 * catalogue through the inventory service, so RLS applies as usual.
 */
export function CommandPalette({ open, onClose, dark, onToggleTheme }) {
  const { can, pharmacy } = useSession();
  const navigate = useNavigate();
  const [query, setQuery] = useState('');
  const [active, setActive] = useState(0);
  const [products, setProducts] = useState({ q: '', items: [], loading: false, error: null });
  const inputRef = useRef(null);
  const listRef = useRef(null);
  const debounced = useDebounced(query.trim(), 200);
  const canSearch = Boolean(pharmacy) && can('inventory.view');

  // Focus the input on open; lock page scroll; restore focus on close.
  useEffect(() => {
    if (!open) return undefined;
    const previous = document.activeElement;
    const t = setTimeout(() => inputRef.current?.focus(), 0);
    const { overflow } = document.body.style;
    document.body.style.overflow = 'hidden';
    return () => { clearTimeout(t); document.body.style.overflow = overflow; previous?.focus?.(); };
  }, [open]);

  // Live product search (two characters or more).
  useEffect(() => {
    if (!open || !canSearch || debounced.length < 2) return undefined;
    let alive = true;
    listProductOptions(pharmacy.id, debounced)
      .then((items) => alive && setProducts({ q: debounced, items: items.slice(0, 6), loading: false, error: null }))
      .catch((error) => alive && setProducts({ q: debounced, items: [], loading: false, error }));
    return () => { alive = false; };
  }, [open, canSearch, pharmacy, debounced]);

  const groups = useMemo(() => {
    const q = query.trim().toLowerCase();
    const match = (label) => !q || label.toLowerCase().includes(q);
    const actions = [
      can('pos.use') && { id: 'a-bill', label: 'New bill', hint: 'Point of sale', icon: ShoppingCart, run: () => navigate('/pos') },
      can('purchases.create') && { id: 'a-grn', label: 'Receive stock', hint: 'Enter a supplier invoice', icon: ClipboardList, run: () => navigate('/purchases/new') },
      can('inventory.edit') && { id: 'a-product', label: 'Add a product', hint: 'Inventory', icon: PackagePlus, run: () => navigate('/inventory?new=1') },
      can('inventory.edit') && { id: 'a-import', label: 'Import products from CSV', hint: 'Inventory', icon: FileUp, run: () => navigate('/inventory?import=1') },
      { id: 'a-theme', label: dark ? 'Switch to light theme' : 'Switch to dark theme', hint: 'Appearance', icon: dark ? Sun : Moon, run: onToggleTheme },
    ].filter(Boolean).filter((a) => match(a.label));
    const pages = NAV.flatMap((g) => g.items.filter((i) => !i.perm || can(i.perm)).map((i) => ({
      id: `p-${i.to}`, label: i.label, hint: g.label, icon: i.icon, run: () => navigate(i.to),
    }))).filter((p) => match(p.label) || match(p.hint));
    const found = canSearch && debounced.length >= 2 && products.q === debounced ? products.items.map((p) => ({
      id: `r-${p.id}`, label: p.name, hint: p.generic_name || p.unit || 'Product', icon: Package, code: p.barcode, run: () => navigate(`/inventory/${p.id}`),
    })) : [];
    return [
      { title: 'Products', items: found },
      { title: 'Actions', items: actions },
      { title: 'Go to', items: pages },
    ].filter((g) => g.items.length);
  }, [query, debounced, products, canSearch, can, navigate, dark, onToggleTheme]);

  const flat = groups.flatMap((g) => g.items);
  const current = Math.min(active, Math.max(0, flat.length - 1));

  useEffect(() => {
    listRef.current?.querySelector(`[data-index="${current}"]`)?.scrollIntoView({ block: 'nearest' });
  }, [current]);

  if (!open) return null;

  function close() {
    setQuery(''); setActive(0);
    onClose();
  }

  function choose(item) {
    if (!item) return;
    close();
    item.run();
  }

  function onKeyDown(e) {
    const n = flat.length;
    if (e.key === 'Escape') { e.preventDefault(); close(); }
    else if (e.key === 'ArrowDown') { e.preventDefault(); if (n) setActive((current + 1) % n); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); if (n) setActive((current - 1 + n) % n); }
    else if (e.key === 'Enter') { e.preventDefault(); choose(flat[current]); }
    else if (e.key === 'Tab') e.preventDefault(); // focus stays in the palette
  }

  const waiting = canSearch && debounced.length >= 2 && products.q !== debounced;
  let index = -1;
  return createPortal(
    <div className="fixed inset-0 z-[60] flex items-start justify-center px-3 pt-[10vh] sm:pt-[14vh]" onKeyDown={onKeyDown}>
      <div className="absolute inset-0 bg-sidebar/60 backdrop-blur-[3px]" onClick={close} aria-hidden />
      <div role="dialog" aria-modal="true" aria-label="Search and jump"
        className="relative w-full max-w-[620px] overflow-hidden rounded-2xl border border-line bg-surface shadow-pop">
        <div className="flex items-center gap-3 border-b border-line px-4">
          {waiting ? <Loader2 size={18} className="shrink-0 animate-spin text-ink-3" aria-hidden /> : <Search size={18} className="shrink-0 text-ink-3" aria-hidden />}
          <input
            ref={inputRef}
            value={query}
            onChange={(e) => { setQuery(e.target.value); setActive(0); }}
            placeholder={canSearch ? 'Search products, screens and actions…' : 'Search screens and actions…'}
            className="h-14 min-w-0 flex-1 bg-transparent text-[15px] text-ink placeholder:text-ink-3 focus:outline-none"
            role="combobox"
            aria-expanded="true"
            aria-controls="palette-list"
            aria-activedescendant={flat[current] ? `palette-${flat[current].id}` : undefined}
            aria-autocomplete="list"
            aria-label="Search"
          />
          <button type="button" onClick={close} className="rounded-md" aria-label="Close search"><Kbd>Esc</Kbd></button>
        </div>
        <div ref={listRef} id="palette-list" role="listbox" aria-label="Results" className="max-h-[min(420px,60vh)] overflow-y-auto scroll-thin p-2">
          {groups.length === 0 && (
            <p className="px-3 py-10 text-center text-sm text-ink-3" role="status">
              {products.error && products.q === debounced ? products.error.message : waiting ? 'Searching…' : `Nothing matches “${query.trim()}”.`}
            </p>
          )}
          {groups.map((g) => (
            <div key={g.title} role="group" aria-label={g.title} className="mb-1 last:mb-0">
              <div className="px-3 pb-1 pt-2 text-[10.5px] font-semibold uppercase tracking-[0.08em] text-ink-3">{g.title}</div>
              {g.items.map((item) => {
                index += 1;
                const i = index;
                const selected = i === current;
                return (
                  <div
                    key={item.id}
                    id={`palette-${item.id}`}
                    role="option"
                    aria-selected={selected}
                    data-index={i}
                    onMouseMove={() => { if (!selected) setActive(i); }}
                    onClick={() => choose(item)}
                    className={`flex cursor-pointer items-center gap-3 rounded-xl px-3 py-2.5 ${selected ? 'bg-primary-soft text-primary-ink' : 'text-ink'}`}
                  >
                    <span className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-lg border ${selected ? 'border-primary/25 bg-surface text-primary' : 'border-line bg-surface-2 text-ink-3'}`}>
                      <item.icon size={16} aria-hidden />
                    </span>
                    <span className="min-w-0 flex-1">
                      <span className="block truncate text-sm font-medium">{item.label}</span>
                      <span className={`block truncate text-xs ${selected ? 'text-primary-ink/75' : 'text-ink-3'}`}>{item.hint}</span>
                    </span>
                    {item.code && <span className="code hidden text-xs text-ink-3 sm:inline">{item.code}</span>}
                    {selected && <CornerDownLeft size={15} className="shrink-0" aria-hidden />}
                  </div>
                );
              })}
            </div>
          ))}
        </div>
        <div className="hidden items-center gap-4 border-t border-line bg-surface-2/60 px-4 py-2.5 text-[11px] text-ink-3 sm:flex">
          <span className="inline-flex items-center gap-1.5"><Kbd>↑</Kbd><Kbd>↓</Kbd> move</span>
          <span className="inline-flex items-center gap-1.5"><Kbd>↵</Kbd> open</span>
          <span className="ml-auto inline-flex items-center gap-1.5"><Kbd>{isMac ? '⌘' : 'Ctrl'}</Kbd><Kbd>K</Kbd> anytime</span>
        </div>
      </div>
    </div>,
    document.body,
  );
}
