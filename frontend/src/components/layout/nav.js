import {
  AlertTriangle, BarChart3, Boxes, ClipboardList, LayoutDashboard, Receipt, Settings, ShoppingCart, Sparkles, Truck, Users,
} from 'lucide-react';

/** Main navigation. `perm` mirrors lib/roles.js; the database still enforces access. */
export const NAV = [
  { label: 'Overview', items: [{ to: '/', label: 'Dashboard', icon: LayoutDashboard, perm: 'dashboard.view', end: true }] },
  { label: 'Sell', items: [
    { to: '/pos', label: 'Point of sale', icon: ShoppingCart, perm: 'pos.use', hint: 'Billing counter' },
    { to: '/sales', label: 'Sales & returns', icon: Receipt, perm: 'sales.view' },
  ] },
  { label: 'Stock', items: [
    { to: '/inventory', label: 'Inventory', icon: Boxes, perm: 'inventory.view' },
    { to: '/alerts', label: 'Expiry & stock alerts', icon: AlertTriangle, perm: 'alerts.view' },
    { to: '/purchases', label: 'Purchases', icon: ClipboardList, perm: 'purchases.view' },
    { to: '/suppliers', label: 'Suppliers', icon: Truck, perm: 'suppliers.view' },
  ] },
  { label: 'Insights', items: [
    { to: '/reports', label: 'Reports', icon: BarChart3, perm: 'reports.view' },
    { to: '/assistant', label: 'Assistant', icon: Sparkles, perm: 'assistant.use' },
  ] },
  { label: 'Manage', items: [
    { to: '/team', label: 'Staff & roles', icon: Users, perm: 'team.manage' },
    { to: '/settings', label: 'Settings', icon: Settings },
  ] },
];

/** True on Apple platforms, where the shortcut is ⌘K rather than Ctrl+K. */
export const isMac = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent);
