import { useCallback, useEffect, useRef, useState } from 'react';
import { useTheme } from '../../hooks/useTheme';
import { Link, NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom';
import {
  AlertTriangle, Bell, Building2, ChevronDown, LogOut, Menu, Moon, Search, ShieldCheck, Sun, X,
} from 'lucide-react';
import toast from 'react-hot-toast';
import { useSession } from '../../context/SessionContext';
import { ROLE_LABELS } from '../../lib/roles';
import { listNotifications, markAllRead, subscribeToPharmacy, unreadCount } from '../../services/notifications';
import { refreshAlertNotifications } from '../../services/insights';
import { timeAgo } from '../../lib/format';
import { Badge } from '../ui/Badge';
import { Kbd } from '../ui/Misc';
import { Logo } from '../ui/Logo';
import { NAV, isMac } from './nav';
import { CommandPalette } from './CommandPalette';

const initials = (s = '?') => s.trim().split(/\s+/).slice(0, 2).map((w) => w[0]).join('').toUpperCase() || '?';

function Sidebar({ onNavigate }) {
  const { can, isPlatformAdmin, pharmacy, memberships, selectPharmacy, profile, role, signOut } = useSession();
  const navigate = useNavigate();
  const link = ({ isActive }) => `group relative flex items-center gap-2.5 rounded-lg px-2.5 py-[7px] text-[13px] transition-colors
    ${isActive
      ? 'bg-white/[0.07] font-medium text-sidebar-ink-strong before:absolute before:-left-3 before:top-1.5 before:bottom-1.5 before:w-[3px] before:rounded-r-full before:bg-primary'
      : 'hover:bg-white/[0.04] hover:text-sidebar-ink-strong'}`;
  const icon = ({ isActive }) => (isActive ? 'text-primary' : 'text-sidebar-ink/80 group-hover:text-sidebar-ink-strong');
  return (
    <div className="relative flex h-full flex-col overflow-hidden bg-sidebar text-sidebar-ink">
      {/* Soft brand light at the top of the rail. */}
      <div className="pointer-events-none absolute -top-24 left-1/2 h-48 w-64 -translate-x-1/2 rounded-full bg-primary/25 blur-3xl" aria-hidden />
      <div className="relative px-4 pb-4 pt-5">
        <Link to="/" onClick={onNavigate} className="inline-flex rounded-lg" aria-label="PharmaTrack Pro home">
          <Logo tone="light" size={32} subtitle="Pharmacy operations" />
        </Link>
      </div>

      {pharmacy && (
        <div className="relative px-3 pb-1">
          <div className="flex items-center gap-2.5 rounded-xl border border-white/[0.07] bg-white/[0.03] p-2">
            <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-lg bg-sidebar-2 text-[11px] font-bold text-sidebar-ink-strong ring-1 ring-white/10" aria-hidden>
              {initials(pharmacy.name)}
            </span>
            {memberships.length > 1 ? (
              <label className="min-w-0 flex-1">
                <span className="sr-only">Pharmacy</span>
                <select value={pharmacy.id} onChange={(e) => { selectPharmacy(e.target.value); navigate('/'); }}
                  className="select-chevron w-full truncate rounded-md bg-transparent py-1 pr-7 text-[13px] font-semibold text-sidebar-ink-strong focus:outline-none [&>option]:bg-sidebar">
                  {memberships.map((m) => <option key={m.pharmacy.id} value={m.pharmacy.id}>{m.pharmacy.name}</option>)}
                </select>
              </label>
            ) : (
              <div className="min-w-0 flex-1">
                <div className="truncate text-[13px] font-semibold text-sidebar-ink-strong" title={pharmacy.name}>{pharmacy.name}</div>
                <div className="truncate text-[11px] text-sidebar-ink/70">{[pharmacy.city, pharmacy.state].filter(Boolean).join(', ') || 'Your pharmacy'}</div>
              </div>
            )}
          </div>
        </div>
      )}

      <nav className="relative flex-1 overflow-y-auto scroll-thin px-3 pb-3" aria-label="Main">
        {pharmacy && NAV.map((group) => {
          const items = group.items.filter((i) => !i.perm || can(i.perm));
          if (!items.length) return null;
          return (
            <div key={group.label} className="mt-4">
              <div className="px-2.5 pb-1.5 text-[10px] font-semibold uppercase tracking-[0.12em] text-sidebar-ink/45">{group.label}</div>
              <div className="space-y-0.5">
                {items.map((item) => (
                  <NavLink key={item.to} to={item.to} end={item.end} onClick={onNavigate} className={link}>
                    {(state) => (<><item.icon size={16} className={icon(state)} aria-hidden />{item.label}</>)}
                  </NavLink>
                ))}
              </div>
            </div>
          );
        })}
        {isPlatformAdmin && (
          <div className="mt-4">
            <div className="px-2.5 pb-1.5 text-[10px] font-semibold uppercase tracking-[0.12em] text-sidebar-ink/45">Platform</div>
            <NavLink to="/platform" onClick={onNavigate} className={link}>
              {(state) => (<><ShieldCheck size={16} className={icon(state)} aria-hidden /> Platform admin</>)}
            </NavLink>
          </div>
        )}
      </nav>

      <div className="relative border-t border-white/[0.07] p-3">
        <div className="flex items-center gap-2.5 rounded-xl p-1.5">
          <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[image:var(--brand-gradient)] text-[11px] font-bold text-white" aria-hidden>
            {initials(profile?.full_name || profile?.email)}
          </div>
          <div className="min-w-0 flex-1">
            <div className="truncate text-[13px] font-medium text-sidebar-ink-strong">{profile?.full_name || profile?.email}</div>
            <div className="text-[11px] text-sidebar-ink/70">{ROLE_LABELS[role] ?? (isPlatformAdmin ? 'Platform admin' : '')}</div>
          </div>
          <button type="button" onClick={signOut} className="rounded-lg p-1.5 transition-colors hover:bg-white/[0.06] hover:text-sidebar-ink-strong" aria-label="Sign out" title="Sign out">
            <LogOut size={16} aria-hidden />
          </button>
        </div>
      </div>
    </div>
  );
}

function NotificationBell() {
  const { pharmacy, role } = useSession();
  const [open, setOpen] = useState(false);
  const [count, setCount] = useState(0);
  const [items, setItems] = useState([]);
  const ref = useRef(null);
  const canRefresh = role && role !== 'cashier';

  useEffect(() => {
    if (!pharmacy) return undefined;
    let alive = true;
    const key = `pharmatrack.alerts.${pharmacy.id}`;
    let seen = false;
    try { seen = Boolean(sessionStorage.getItem(key)); } catch { /* ignore */ }
    // Materialise expiry/stock alerts once per browser session per pharmacy.
    const refresh = canRefresh && !seen
      ? refreshAlertNotifications(pharmacy.id).then(() => { try { sessionStorage.setItem(key, '1'); } catch { /* ignore */ } }).catch(() => {})
      : Promise.resolve();
    refresh.then(() => unreadCount(pharmacy.id)).then((n) => alive && setCount(n)).catch(() => {});
    const unsubscribe = subscribeToPharmacy(pharmacy.id, {
      onNotification: (n) => {
        setCount((c) => c + 1);
        if (n.severity === 'critical') toast(n.title, { icon: <AlertTriangle size={16} className="text-danger" aria-hidden /> });
      },
    });
    return () => { alive = false; unsubscribe(); };
  }, [pharmacy, canRefresh]);

  useEffect(() => {
    if (!open || !pharmacy) return undefined;
    listNotifications(pharmacy.id, { limit: 8 }).then(setItems).catch(() => setItems([]));
    const onClick = (e) => { if (!ref.current?.contains(e.target)) setOpen(false); };
    document.addEventListener('mousedown', onClick);
    return () => document.removeEventListener('mousedown', onClick);
  }, [open, pharmacy]);

  async function readAll() {
    try {
      await markAllRead(pharmacy.id);
      setCount(0);
      setItems((list) => list.map((n) => ({ ...n, read_at: n.read_at || new Date().toISOString() })));
    } catch (e) { toast.error(e.message); }
  }

  const dot = { critical: 'bg-danger', warning: 'bg-warning', info: 'bg-info' };
  return (
    <div className="relative" ref={ref}>
      <button type="button" onClick={() => setOpen((o) => !o)} aria-label={`Notifications${count ? `, ${count} unread` : ''}`} aria-expanded={open}
        className="relative inline-flex h-9 w-9 items-center justify-center rounded-xl text-ink-2 transition-colors hover:bg-surface-2 hover:text-ink">
        <Bell size={18} aria-hidden />
        {count > 0 && <span className="absolute right-1 top-1 min-w-[16px] rounded-full bg-danger px-1 text-center text-[10px] font-semibold leading-4 text-on-danger num">{count > 99 ? '99+' : count}</span>}
      </button>
      {open && (
        <div className="absolute right-0 top-11 z-40 w-[min(360px,calc(100vw-24px))] overflow-hidden rounded-2xl border border-line bg-surface shadow-pop">
          <div className="flex items-center justify-between border-b border-line px-4 py-2.5">
            <span className="text-sm font-semibold">Notifications</span>
            {count > 0 && <button type="button" onClick={readAll} className="text-xs font-medium text-primary hover:underline">Mark all read</button>}
          </div>
          <ul className="max-h-[360px] overflow-y-auto scroll-thin">
            {items.length === 0 && <li className="px-4 py-8 text-center text-sm text-ink-3">You're all caught up.</li>}
            {items.map((n) => (
              <li key={n.id}>
                <Link to={n.link || '/notifications'} onClick={() => setOpen(false)}
                  className={`flex gap-3 px-4 py-2.5 hover:bg-surface-2 ${n.read_at ? 'opacity-70' : ''}`}>
                  <span className={`mt-1.5 h-2 w-2 shrink-0 rounded-full ${dot[n.severity] || 'bg-ink-3'}`} aria-hidden />
                  <span className="min-w-0">
                    <span className="block text-[13px] font-medium text-ink">{n.title}</span>
                    {n.body && <span className="block truncate text-xs text-ink-3">{n.body}</span>}
                    <span className="block text-[11px] text-ink-3">{timeAgo(n.created_at)}</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
          <Link to="/notifications" onClick={() => setOpen(false)} className="block border-t border-line px-4 py-2.5 text-center text-xs font-medium text-primary hover:bg-surface-2">View all</Link>
        </div>
      )}
    </div>
  );
}

function Topbar({ onMenu, onSearch, dark, toggleTheme }) {
  const { pharmacy, branches, branch, membership, selectBranch } = useSession();
  return (
    <header className="no-print sticky top-0 z-30 flex h-14 items-center gap-2 border-b border-line bg-surface/80 px-3 backdrop-blur-xl backdrop-saturate-150 sm:px-5">
      <button type="button" onClick={onMenu} className="rounded-xl p-2 text-ink-2 hover:bg-surface-2 lg:hidden" aria-label="Open menu">
        <Menu size={18} aria-hidden />
      </button>
      {branch && (
        <div className="flex min-w-0 items-center gap-1.5 text-sm">
          <Building2 size={15} className="shrink-0 text-ink-3" aria-hidden />
          {branches.length > 1 && !membership?.branch_id ? (
            <label className="relative">
              <span className="sr-only">Branch</span>
              <select value={branch.id} onChange={(e) => selectBranch(e.target.value)}
                className="max-w-[160px] appearance-none truncate rounded-lg bg-transparent py-1 pl-1 pr-6 font-medium text-ink hover:bg-surface-2">
                {branches.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
              </select>
              <ChevronDown size={14} className="pointer-events-none absolute right-1 top-1/2 -translate-y-1/2 text-ink-3" aria-hidden />
            </label>
          ) : <span className="truncate font-medium text-ink">{branch.name}</span>}
        </div>
      )}
      {pharmacy?.is_demo && <Badge tone="info" className="ml-1 hidden sm:inline-flex">Demo data</Badge>}
      {pharmacy?.status === 'trial' && <Badge tone="neutral" className="ml-1 hidden md:inline-flex">Trial</Badge>}

      <button type="button" onClick={onSearch}
        className="ml-auto hidden h-9 w-[min(340px,36vw)] items-center gap-2.5 rounded-xl border border-line bg-surface-2/70 px-3 text-left text-[13px] text-ink-3 transition-colors hover:border-line-strong hover:bg-surface md:flex"
        aria-label="Search products, screens and actions" aria-keyshortcuts={isMac ? 'Meta+K' : 'Control+K'}>
        <Search size={15} aria-hidden />
        <span className="flex-1 truncate">Search or jump to…</span>
        <span className="flex items-center gap-1"><Kbd>{isMac ? '⌘' : 'Ctrl'}</Kbd><Kbd>K</Kbd></span>
      </button>
      <div className="ml-auto flex items-center gap-1 md:ml-2">
        <button type="button" onClick={onSearch} className="inline-flex h-9 w-9 items-center justify-center rounded-xl text-ink-2 hover:bg-surface-2 md:hidden" aria-label="Search">
          <Search size={17} aria-hidden />
        </button>
        <button type="button" onClick={toggleTheme} className="inline-flex h-9 w-9 items-center justify-center rounded-xl text-ink-2 transition-colors hover:bg-surface-2 hover:text-ink"
          aria-label={dark ? 'Switch to light theme' : 'Switch to dark theme'}>
          {dark ? <Sun size={17} aria-hidden /> : <Moon size={17} aria-hidden />}
        </button>
        {pharmacy && <NotificationBell />}
      </div>
    </header>
  );
}

export function AppShell() {
  const [menu, setMenu] = useState(false);
  const [palette, setPalette] = useState(false);
  const [dark, toggleTheme] = useTheme();
  const location = useLocation();
  const fullBleed = location.pathname.startsWith('/pos');

  useEffect(() => {
    function onKey(e) {
      if ((e.metaKey || e.ctrlKey) && !e.altKey && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setPalette((o) => !o);
      }
    }
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  useEffect(() => {
    if (!menu) return undefined;
    const onKey = (e) => { if (e.key === 'Escape') setMenu(false); };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [menu]);

  const closePalette = useCallback(() => setPalette(false), []);

  return (
    <div className="flex min-h-screen bg-bg">
      <aside className="no-print sticky top-0 hidden h-screen w-[248px] shrink-0 lg:block"><Sidebar /></aside>
      {menu && (
        <div className="no-print fixed inset-0 z-50 lg:hidden" role="dialog" aria-modal="true" aria-label="Menu">
          <div className="absolute inset-0 bg-sidebar/60 backdrop-blur-[2px]" onClick={() => setMenu(false)} aria-hidden />
          <div className="relative h-full w-[272px] max-w-[85vw] shadow-pop">
            <Sidebar onNavigate={() => setMenu(false)} />
            <button type="button" onClick={() => setMenu(false)} className="absolute right-2 top-4 rounded-lg p-1.5 text-sidebar-ink hover:bg-white/5" aria-label="Close menu">
              <X size={18} aria-hidden />
            </button>
          </div>
        </div>
      )}
      <div className="flex min-w-0 flex-1 flex-col">
        <Topbar onMenu={() => setMenu(true)} onSearch={() => setPalette(true)} dark={dark} toggleTheme={toggleTheme} />
        <main className={`min-w-0 flex-1 ${fullBleed ? '' : 'mx-auto w-full max-w-[1320px] px-4 py-5 sm:px-6 sm:py-7'}`}>
          <Outlet />
        </main>
      </div>
      <CommandPalette open={palette} onClose={closePalette} dark={dark} onToggleTheme={toggleTheme} />
    </div>
  );
}
