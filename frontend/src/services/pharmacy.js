import { supabase, unwrap, rpc } from '../lib/supabase';
import { apiRequest } from '../lib/api';

/**
 * Load the signed-in user's profile. Accounts created before the database was
 * set up have no profile row; ensure_profile() creates it from the auth record.
 */
export async function getProfile(userId) {
  const existing = unwrap(await supabase.from('profiles').select('*').eq('id', userId).maybeSingle());
  if (existing) return existing;
  return rpc('ensure_profile');
}

export async function updateProfile(userId, { full_name, phone }) {
  return unwrap(await supabase.from('profiles').update({ full_name, phone: phone || null }).eq('id', userId).select().single());
}

/** Pharmacies the user belongs to, with their role in each. */
export async function listMemberships(userId) {
  return unwrap(await supabase.from('pharmacy_members')
    .select('id, role, branch_id, is_active, pharmacy:pharmacies(*)')
    .eq('user_id', userId)
    .eq('is_active', true)
    .order('created_at'));
}

export function createPharmacy({ name, phone, gstin, address, city, state, branchName }) {
  return rpc('create_pharmacy', {
    p_name: name, p_phone: phone || null, p_gstin: gstin || null, p_address: address || null,
    p_city: city || null, p_state: state || null, p_branch_name: branchName || 'Main Store',
  });
}

const PHARMACY_FIELDS = ['name', 'legal_name', 'gstin', 'drug_license_no', 'phone', 'email', 'address', 'city', 'state', 'pincode', 'settings', 'logo_path'];

export async function updatePharmacy(id, input) {
  const out = {};
  for (const k of PHARMACY_FIELDS) {
    if (!(k in input)) continue;
    const v = input[k];
    out[k] = typeof v === 'string' ? (v.trim() === '' ? null : v.trim()) : v;
  }
  if (out.gstin) out.gstin = out.gstin.toUpperCase();
  return unwrap(await supabase.from('pharmacies').update(out).eq('id', id).select().single());
}

export async function listBranches(pharmacyId) {
  return unwrap(await supabase.from('branches').select('*').eq('pharmacy_id', pharmacyId).order('is_default', { ascending: false }).order('name'));
}

export async function createBranch(pharmacyId, { name, address, phone }) {
  return unwrap(await supabase.from('branches').insert({ pharmacy_id: pharmacyId, name, address: address || null, phone: phone || null }).select().single());
}

export async function updateBranch(id, input) {
  return unwrap(await supabase.from('branches').update(input).eq('id', id).select().single());
}

// ---- Staff -----------------------------------------------------------------

export async function listMembers(pharmacyId) {
  return unwrap(await supabase.from('pharmacy_members')
    .select('id, user_id, role, branch_id, is_active, created_at, profile:profiles!pharmacy_members_user_id_fkey(full_name, email, phone)')
    .eq('pharmacy_id', pharmacyId)
    .order('created_at'));
}

export async function updateMember(memberId, input) {
  return unwrap(await supabase.from('pharmacy_members').update(input).eq('id', memberId).select().single());
}

/**
 * Add a staff member by email (owner only, enforced in the database).
 * Existing accounts join immediately; new emails get a pending invite that is
 * accepted automatically when that person signs up.
 */
export function addStaffMember(pharmacyId, { email, fullName, role, branchId }) {
  return rpc('add_staff_member', {
    p_pharmacy_id: pharmacyId, p_email: email, p_role: role,
    p_full_name: fullName || null, p_branch_id: branchId || null,
  });
}

export async function listInvites(pharmacyId) {
  return unwrap(await supabase.from('pharmacy_invites')
    .select('id, email, full_name, role, branch_id, created_at')
    .eq('pharmacy_id', pharmacyId).is('accepted_at', null).order('created_at', { ascending: false }));
}

export async function revokeInvite(inviteId) {
  return unwrap(await supabase.from('pharmacy_invites').delete().eq('id', inviteId));
}

/** Which optional server features are available (never throws). */
export async function serverCapabilities() {
  try {
    return await apiRequest('/health', { timeout: 4000 });
  } catch {
    return { status: 'down', ai: false, staff_passwords: false };
  }
}

/** Create a login with a temporary password — needs the backend's service-role key. */
export function inviteMember(pharmacyId, body) {
  return apiRequest(`/pharmacies/${pharmacyId}/members`, { method: 'POST', body });
}

// ---- Audit -----------------------------------------------------------------

export async function listAuditLog(pharmacyId, limit = 100) {
  return unwrap(await supabase.from('audit_logs')
    .select('id, action, entity, entity_id, details, created_at, profiles(full_name)')
    .eq('pharmacy_id', pharmacyId).order('created_at', { ascending: false }).limit(limit));
}

// ---- Platform (super admin) -------------------------------------------------

export const platformOverview = () => rpc('platform_overview');

export const platformUpdatePharmacy = (pharmacyId, { status, plan, renewsAt, reason }) =>
  rpc('platform_update_pharmacy', {
    p_pharmacy_id: pharmacyId, p_status: status || null, p_plan: plan || null,
    p_plan_renews_at: renewsAt || null, p_reason: reason || null,
  });
