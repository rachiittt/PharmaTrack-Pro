import { useState } from 'react';
import toast from 'react-hot-toast';
import { Mail, UserPlus, Users } from 'lucide-react';
import { useSession } from '../context/SessionContext';
import { useAsync } from '../hooks/useAsync';
import { addStaffMember, inviteMember, listAuditLog, listInvites, listMembers, revokeInvite, serverCapabilities, updateMember } from '../services/pharmacy';
import { ROLE_DESCRIPTIONS, ROLE_LABELS } from '../lib/roles';
import { dateTime, date, money } from '../lib/format';
import { Button } from '../components/ui/Button';
import { BareSelect, Checkbox, Input, Select } from '../components/ui/Field';
import { Panel } from '../components/ui/Panel';
import { DataTable } from '../components/ui/DataTable';
import { Modal, ConfirmDialog } from '../components/ui/Modal';
import { PageHeader } from '../components/ui/Misc';
import { Badge } from '../components/ui/Badge';
import { EmptyState, ErrorState, InlineAlert } from '../components/ui/States';

const ROLES = ['manager', 'pharmacist', 'cashier'];

function InviteModal({ onClose, onDone }) {
  const { pharmacy, branches } = useSession();
  const caps = useAsync(serverCapabilities, []);
  const [form, setForm] = useState({ email: '', full_name: '', role: 'cashier', branch_id: '', usePassword: false, temporary_password: '' });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const canSetPassword = Boolean(caps.data?.staff_passwords);

  async function submit(e) {
    e.preventDefault();
    setBusy(true); setError(null);
    const email = form.email.trim();
    const name = form.full_name.trim() || email;
    try {
      if (form.usePassword && canSetPassword) {
        await inviteMember(pharmacy.id, {
          email, full_name: form.full_name.trim(), role: form.role, branch_id: form.branch_id || null,
          temporary_password: form.temporary_password,
        });
        toast.success(`${name} can now sign in with the temporary password`);
      } else {
        const res = await addStaffMember(pharmacy.id, { email, fullName: form.full_name.trim(), role: form.role, branchId: form.branch_id });
        toast.success(res.status === 'invited'
          ? `Invite saved — ${email} joins as ${ROLE_LABELS[form.role]} when they sign up`
          : `${name} added as ${ROLE_LABELS[form.role]}`, { duration: 6000 });
      }
      onDone(); onClose();
    } catch (err) { setError(err.message); } finally { setBusy(false); }
  }

  return (
    <Modal open onClose={onClose} title="Add staff member" size="md"
      description="They sign in with their own email. If they don't have an account yet, they join automatically when they sign up."
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button type="submit" form="invite-form" loading={busy}>Add member</Button></>}>
      <form id="invite-form" onSubmit={submit} className="space-y-4">
        {error && <InlineAlert tone="danger">{error}</InlineAlert>}
        <div className="grid gap-4 sm:grid-cols-2">
          <Input label="Full name" required value={form.full_name} onChange={set('full_name')} />
          <Input label="Email" type="email" required value={form.email} onChange={set('email')} />
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          <Select label="Role" value={form.role} onChange={set('role')} options={ROLES.map((r) => ({ value: r, label: ROLE_LABELS[r] }))} hint={ROLE_DESCRIPTIONS[form.role]} />
          <Select label="Branch" value={form.branch_id} onChange={set('branch_id')} placeholder="All branches"
            options={branches.map((b) => ({ value: b.id, label: b.name }))} hint="Pin cashiers to the counter they work at" />
        </div>
        {canSetPassword ? (
          <>
            <Checkbox checked={form.usePassword} onChange={(e) => setForm({ ...form, usePassword: e.target.checked })}
              label="Create the login now with a temporary password" description="For staff without email access. Share it in person; they can change it under Settings." />
            {form.usePassword && <Input label="Temporary password" type="text" minLength={10} required value={form.temporary_password} onChange={set('temporary_password')} hint="At least 10 characters" />}
          </>
        ) : (
          <p className="rounded-lg bg-surface-2 px-3 py-2.5 text-xs text-ink-3">
            Next step for them: open PharmaTrack, choose <strong className="text-ink-2">Create an account</strong> and sign up with <strong className="text-ink-2">{form.email.trim() || 'this email'}</strong>.
          </p>
        )}
      </form>
    </Modal>
  );
}

const ACTION_LABELS = {
  'sale.create': 'Bill created', 'sale.cancel': 'Bill cancelled', 'sale.return': 'Return', 'purchase.receive': 'Stock received',
  'purchase.payment': 'Supplier payment', 'stock.adjust': 'Stock adjusted', 'stock.opening': 'Opening stock', 'member.invite': 'Staff added',
  'pharmacy.create': 'Pharmacy created', insert: 'Created', update: 'Updated', delete: 'Deleted',
};

export default function Team() {
  const { pharmacy, branches, user } = useSession();
  const [inviting, setInviting] = useState(false);
  const [removing, setRemoving] = useState(null);
  const members = useAsync(() => listMembers(pharmacy.id), [pharmacy.id]);
  const audit = useAsync(() => listAuditLog(pharmacy.id, 60), [pharmacy.id]);
  const invites = useAsync(() => listInvites(pharmacy.id), [pharmacy.id]);
  const reloadAll = () => { members.reload(); invites.reload(); audit.reload(); };

  async function cancelInvite(invite) {
    try { await revokeInvite(invite.id); toast.success(`Invite for ${invite.email} cancelled`); invites.reload(); }
    catch (e) { toast.error(e.message); }
  }

  async function change(member, patch, message) {
    try { await updateMember(member.id, patch); toast.success(message); members.reload(); audit.reload(); }
    catch (e) { toast.error(e.message); }
  }

  return (
    <>
      <PageHeader title="Staff & roles" description="Who can sign in to this pharmacy, and what they can do"
        actions={<Button icon={UserPlus} onClick={() => setInviting(true)}>Add staff</Button>} />
      <Panel padded={false}>
        {members.error ? <ErrorState error={members.error} onRetry={members.reload} /> : (
          <DataTable loading={members.loading} rows={members.data}
            rowClassName={(m) => (m.is_active ? '' : 'opacity-55')}
            columns={[
              { key: 'name', header: 'Name', render: (m) => (
                <div><span className="font-medium">{m.profile?.full_name || m.profile?.email}</span>{m.user_id === user.id && <Badge className="ml-2">You</Badge>}
                  <div className="text-xs text-ink-3">{m.profile?.email}</div></div>
              ) },
              { key: 'role', header: 'Role', render: (m) => (m.role === 'owner' || m.user_id === user.id
                ? <Badge tone="primary">{ROLE_LABELS[m.role]}</Badge>
                : <BareSelect value={m.role} aria-label={`Role for ${m.profile?.full_name}`} className="h-8 w-36 text-[13px]"
                  onChange={(e) => change(m, { role: e.target.value }, `Role changed to ${ROLE_LABELS[e.target.value]}`)}
                  options={ROLES.map((r) => ({ value: r, label: ROLE_LABELS[r] }))} />) },
              { key: 'branch', header: 'Branch', hideBelow: 'sm', render: (m) => (m.role === 'owner'
                ? <span className="text-ink-3">All</span>
                : <BareSelect value={m.branch_id || ''} aria-label="Branch" className="h-8 w-40 text-[13px]"
                  onChange={(e) => change(m, { branch_id: e.target.value || null }, 'Branch updated')}
                  options={[{ value: '', label: 'All branches' }, ...branches.map((b) => ({ value: b.id, label: b.name }))]} />) },
              { key: 'since', header: 'Added', hideBelow: 'md', render: (m) => date(m.created_at) },
              { key: 'status', header: '', render: (m) => (m.role === 'owner' ? null : m.is_active
                ? <Button size="xs" variant="ghost" onClick={() => setRemoving(m)}>Deactivate</Button>
                : <Button size="xs" variant="ghost" onClick={() => change(m, { is_active: true }, 'Access restored')}>Reactivate</Button>) },
            ]}
            empty={<EmptyState icon={Users} title="Only you so far" action={<Button icon={UserPlus} onClick={() => setInviting(true)}>Add staff</Button>} />} />
        )}
      </Panel>

      {invites.data?.length > 0 && (
        <Panel className="mt-4" title="Waiting to sign up" description="They join automatically when they create an account with this email." padded={false}>
          <ul className="divide-y divide-line">
            {invites.data.map((i) => (
              <li key={i.id} className="flex flex-wrap items-center gap-3 px-4 py-3 text-sm">
                <Mail size={15} className="text-ink-3" aria-hidden />
                <span className="min-w-0 flex-1">
                  <span className="font-medium">{i.full_name || i.email}</span>
                  {i.full_name && <span className="ml-2 text-ink-3">{i.email}</span>}
                </span>
                <Badge>{ROLE_LABELS[i.role]}</Badge>
                <span className="text-xs text-ink-3">{branches.find((b) => b.id === i.branch_id)?.name ?? 'All branches'}</span>
                <span className="text-xs text-ink-3">since {date(i.created_at)}</span>
                <Button size="xs" variant="ghost" onClick={() => cancelInvite(i)}>Cancel invite</Button>
              </li>
            ))}
          </ul>
        </Panel>
      )}

      <Panel className="mt-4" title="Activity log" description="Recent changes by anyone in this pharmacy" padded={false}>
        <DataTable loading={audit.loading} rows={audit.data} columns={[
          { key: 'created_at', header: 'When', render: (a) => <span className="whitespace-nowrap text-ink-2">{dateTime(a.created_at)}</span> },
          { key: 'who', header: 'Who', render: (a) => a.profiles?.full_name || 'System' },
          { key: 'action', header: 'Action', render: (a) => <span>{ACTION_LABELS[a.action] ?? a.action} <span className="text-ink-3">· {a.entity.replace(/_/g, ' ')}</span></span> },
          { key: 'detail', header: 'Detail', hideBelow: 'md', render: (a) => (
            <span className="block max-w-[420px] truncate text-xs text-ink-3">
              {a.details?.invoice_no || a.details?.reference_no || a.details?.reason || a.details?.name || a.details?.email || ''}
              {a.details?.total != null && ` · ${money(a.details.total)}`}
            </span>
          ) },
        ]} empty={<EmptyState compact title="No activity yet" />} />
      </Panel>

      {inviting && <InviteModal onClose={() => setInviting(false)} onDone={reloadAll} />}
      <ConfirmDialog open={Boolean(removing)} onClose={() => setRemoving(null)} title={`Deactivate ${removing?.profile?.full_name}?`} confirmLabel="Deactivate"
        onConfirm={async () => { await change(removing, { is_active: false }, 'Access removed'); setRemoving(null); }}>
        They will be signed out of this pharmacy immediately. Their past bills and changes stay in the records.
      </ConfirmDialog>
    </>
  );
}
