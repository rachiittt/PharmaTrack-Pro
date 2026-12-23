import { useState } from 'react';
import toast from 'react-hot-toast';
import { Building2, Check, LogOut, Store, UserPlus } from 'lucide-react';
import { useSession } from '../context/SessionContext';
import { createPharmacy } from '../services/pharmacy';
import { Button } from '../components/ui/Button';
import { Input } from '../components/ui/Field';
import { InlineAlert } from '../components/ui/States';
import { Logo } from '../components/ui/Logo';

const STATES = ['Andhra Pradesh', 'Assam', 'Bihar', 'Chandigarh', 'Chhattisgarh', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu and Kashmir', 'Jharkhand', 'Karnataka', 'Kerala', 'Madhya Pradesh', 'Maharashtra', 'Odisha', 'Puducherry', 'Punjab', 'Rajasthan', 'Tamil Nadu', 'Telangana', 'Uttar Pradesh', 'Uttarakhand', 'West Bengal'];

/** First run for a new owner: create the pharmacy (and its first branch). */
export default function Onboarding() {
  const { profile, refresh, signOut, memberships } = useSession();
  const [form, setForm] = useState({ name: '', phone: profile?.phone || '', gstin: '', address: '', city: '', state: '', branchName: 'Main Store' });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const gstinInvalid = form.gstin && !/^[0-9A-Z]{15}$/.test(form.gstin.trim().toUpperCase());

  async function submit(e) {
    e.preventDefault();
    if (gstinInvalid) return;
    setBusy(true); setError(null);
    try {
      await createPharmacy(form);
      await refresh();
      toast.success(`${form.name} is ready`);
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="relative min-h-screen overflow-hidden bg-bg px-4 py-8">
      <div className="pointer-events-none absolute inset-x-0 top-0 h-80 bg-dotgrid [mask-image:linear-gradient(to_bottom,black,transparent)]" aria-hidden />
      <div className="pointer-events-none absolute -top-40 left-1/2 h-80 w-[700px] max-w-[160vw] -translate-x-1/2 rounded-full bg-[image:var(--brand-gradient)] opacity-[0.14] blur-[100px]" aria-hidden />
      <div className="relative mx-auto max-w-xl">
        <div className="mb-10 flex items-center justify-between">
          <Logo size={30} />
          <Button variant="ghost" size="sm" icon={LogOut} onClick={signOut}>Sign out</Button>
        </div>
        <ol className="mb-6 flex flex-wrap items-center gap-2 text-xs font-medium" aria-label="Setup steps">
          <li className="inline-flex items-center gap-1.5 rounded-full bg-success-soft px-2.5 py-1 text-success"><Check size={13} aria-hidden /> Account created</li>
          <li className="inline-flex items-center gap-1.5 rounded-full bg-primary px-2.5 py-1 text-on-primary" aria-current="step"><Store size={13} aria-hidden /> Your pharmacy</li>
          <li className="inline-flex items-center gap-1.5 rounded-full border border-line bg-surface px-2.5 py-1 text-ink-3"><UserPlus size={13} aria-hidden /> Invite staff (later)</li>
        </ol>
        <h1 className="text-[28px] font-bold leading-tight text-ink">Set up your pharmacy</h1>
        <p className="mt-1.5 text-sm text-ink-3">
          You'll be the owner. You can add branches and invite staff afterwards.
          {memberships.length === 0 && ' If you were expecting to join an existing pharmacy, ask its owner to invite this email address.'}
        </p>
        <form onSubmit={submit} className="mt-6 space-y-4 rounded-2xl border border-line bg-surface p-5 shadow-raise sm:p-6">
          <div className="-mx-5 -mt-5 mb-1 flex items-center gap-3 rounded-t-2xl border-b border-line bg-surface-2/60 px-5 py-3.5 sm:-mx-6 sm:-mt-6 sm:px-6">
            <span className="flex h-8 w-8 items-center justify-center rounded-lg bg-primary-soft text-primary"><Building2 size={16} aria-hidden /></span>
            <div className="text-sm"><div className="font-semibold text-ink">Store details</div><div className="text-xs text-ink-3">Printed on every bill and GST invoice</div></div>
          </div>
          {error && <InlineAlert tone="danger">{error}</InlineAlert>}
          <Input label="Pharmacy name" required value={form.name} onChange={set('name')} placeholder="e.g. Shree Medical Store" />
          <div className="grid gap-4 sm:grid-cols-2">
            <Input label="Phone" type="tel" value={form.phone} onChange={set('phone')} />
            <Input label="GSTIN" value={form.gstin} onChange={set('gstin')} inputClassName="code uppercase" maxLength={15}
              error={gstinInvalid ? 'GSTIN has 15 letters/digits' : null} hint="Printed on tax invoices" />
          </div>
          <Input label="Address" value={form.address} onChange={set('address')} />
          <div className="grid gap-4 sm:grid-cols-2">
            <Input label="City" value={form.city} onChange={set('city')} />
            <Input label="State" value={form.state} onChange={set('state')} list="states" />
            <datalist id="states">{STATES.map((s) => <option key={s} value={s} />)}</datalist>
          </div>
          <Input label="First branch name" value={form.branchName} onChange={set('branchName')} hint="You can rename it or add more later" />
          <Button type="submit" size="lg" className="w-full" loading={busy} disabled={form.name.trim().length < 2}>Create pharmacy</Button>
        </form>
      </div>
    </div>
  );
}
