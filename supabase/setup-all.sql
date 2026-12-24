-- PharmaTrack Pro: all migrations in order (generated from supabase/migrations).
-- First-time setup: paste into Supabase Dashboard -> SQL Editor -> New query -> Run.

-- ===== FILE: supabase/migrations/20261114000001_tenancy.sql =====
-- ============================================================================
-- PharmaTrack Pro — 001 Tenancy, identity and access control
--
-- Multi-tenant model:
--   auth.users 1─1 profiles
--   pharmacies 1─* branches
--   pharmacies *─* profiles  (via pharmacy_members, carrying a role)
--
-- Every business table carries pharmacy_id and is protected by RLS using the
-- helper functions defined here. The database is the security boundary; the
-- frontend only hides UI the user cannot use.
-- ============================================================================

create extension if not exists pgcrypto;

create schema if not exists private;
revoke all on schema private from public;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
create type public.member_role as enum ('owner', 'manager', 'pharmacist', 'cashier');
create type public.pharmacy_status as enum ('trial', 'active', 'suspended');
create type public.subscription_plan as enum ('free', 'starter', 'pro', 'enterprise');

-- ---------------------------------------------------------------------------
-- Profiles (one per auth user)
-- ---------------------------------------------------------------------------
create table public.profiles (
  id                uuid primary key references auth.users (id) on delete cascade,
  email             text not null,
  full_name         text not null default '',
  phone             text,
  is_platform_admin boolean not null default false,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create unique index profiles_email_key on public.profiles (lower(email));

-- ---------------------------------------------------------------------------
-- Pharmacies (tenants)
-- ---------------------------------------------------------------------------
create table public.pharmacies (
  id              uuid primary key default gen_random_uuid(),
  name            text not null check (length(trim(name)) between 2 and 120),
  legal_name      text,
  gstin           text check (gstin is null or gstin ~ '^[0-9A-Z]{15}$'),
  drug_license_no text,
  phone           text,
  email           text,
  address         text,
  city            text,
  state           text,
  pincode         text,
  logo_path       text,
  status          public.pharmacy_status not null default 'trial',
  plan            public.subscription_plan not null default 'free',
  plan_renews_at  date,
  is_demo         boolean not null default false,
  -- Owner-configurable thresholds. Validated by private.validate_settings().
  settings        jsonb not null default jsonb_build_object(
                    'expiry_warning_days', 90,
                    'expiry_critical_days', 30,
                    'low_stock_default', 10,
                    'slow_moving_days', 45,
                    'dead_stock_days', 120,
                    'max_discount_pct', 20,
                    'cashier_max_discount_pct', 5,
                    'invoice_prefix', 'INV',
                    'prices_include_tax', true
                  ),
  created_by      uuid references public.profiles (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index pharmacies_status_idx on public.pharmacies (status);
create index pharmacies_created_by_idx on public.pharmacies (created_by);

create table public.branches (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  name        text not null check (length(trim(name)) between 1 and 120),
  address     text,
  phone       text,
  is_default  boolean not null default false,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (pharmacy_id, name)
);
create index branches_pharmacy_idx on public.branches (pharmacy_id);
create unique index branches_one_default on public.branches (pharmacy_id) where is_default;

create table public.pharmacy_members (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  role        public.member_role not null,
  branch_id   uuid references public.branches (id) on delete set null,  -- null = all branches
  is_active   boolean not null default true,
  invited_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),
  unique (pharmacy_id, user_id)
);
create index pharmacy_members_user_idx on public.pharmacy_members (user_id);
create index pharmacy_members_branch_idx on public.pharmacy_members (branch_id);

-- ---------------------------------------------------------------------------
-- Access helpers. SECURITY DEFINER so they can read membership without
-- recursing through RLS; they only ever answer about auth.uid().
-- ---------------------------------------------------------------------------
create or replace function private.is_platform_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.is_platform_admin from public.profiles p where p.id = (select auth.uid())), false);
$$;

create or replace function private.member_role(p_pharmacy_id uuid)
returns public.member_role language sql stable security definer set search_path = '' as $$
  select m.role
  from public.pharmacy_members m
  join public.pharmacies ph on ph.id = m.pharmacy_id
  where m.pharmacy_id = p_pharmacy_id
    and m.user_id = (select auth.uid())
    and m.is_active
    and ph.status <> 'suspended';
$$;

create or replace function private.is_member(p_pharmacy_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.member_role(p_pharmacy_id) is not null;
$$;

create or replace function private.has_role(p_pharmacy_id uuid, p_roles public.member_role[])
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.member_role(p_pharmacy_id) = any (p_roles), false);
$$;

-- Raises unless the caller holds one of the roles. Used inside RPCs.
create or replace function private.require_role(p_pharmacy_id uuid, p_roles public.member_role[])
returns public.member_role language plpgsql stable security definer set search_path = '' as $$
declare v_role public.member_role;
begin
  if (select auth.uid()) is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  v_role := private.member_role(p_pharmacy_id);
  if v_role is null or not (v_role = any (p_roles)) then
    raise exception 'You do not have permission to perform this action' using errcode = '42501';
  end if;
  return v_role;
end;
$$;

grant usage on schema private to authenticated, service_role;
grant execute on all functions in schema private to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Settings validation
-- ---------------------------------------------------------------------------
create or replace function private.validate_settings()
returns trigger language plpgsql set search_path = '' as $$
declare s jsonb := new.settings;
begin
  if (s->>'expiry_warning_days')::int not between 1 and 730
     or (s->>'expiry_critical_days')::int not between 1 and 365
     or (s->>'expiry_critical_days')::int > (s->>'expiry_warning_days')::int
     or (s->>'low_stock_default')::int not between 0 and 100000
     or (s->>'slow_moving_days')::int not between 7 and 365
     or (s->>'dead_stock_days')::int not between 14 and 730
     or (s->>'max_discount_pct')::numeric not between 0 and 100
     or (s->>'cashier_max_discount_pct')::numeric not between 0 and 100
     or (s->>'cashier_max_discount_pct')::numeric > (s->>'max_discount_pct')::numeric
     or coalesce(s->>'invoice_prefix', '') !~ '^[A-Z0-9-]{1,10}$' then
    raise exception 'Invalid pharmacy settings' using errcode = '22023';
  end if;
  return new;
exception when invalid_text_representation or null_value_not_allowed then
  raise exception 'Invalid pharmacy settings' using errcode = '22023';
end;
$$;

create trigger pharmacies_validate_settings
  before insert or update of settings on public.pharmacies
  for each row execute function private.validate_settings();

-- ---------------------------------------------------------------------------
-- updated_at helper
-- ---------------------------------------------------------------------------
create or replace function private.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function private.touch_updated_at();
create trigger pharmacies_touch before update on public.pharmacies
  for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Profile bootstrap: every auth user gets a profile row.
-- ---------------------------------------------------------------------------
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, email, full_name, phone)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    new.raw_user_meta_data->>'phone'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- Users cannot grant themselves platform admin through a profile update.
create or replace function private.protect_profile_columns()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.is_platform_admin := old.is_platform_admin;
    new.email := old.email;
    new.id := old.id;
  end if;
  return new;
end;
$$;

create trigger profiles_protect before update on public.profiles
  for each row execute function private.protect_profile_columns();

-- Pharmacy status/plan/demo flag are controlled by the platform, not tenants.
create or replace function private.protect_pharmacy_columns()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon') and not private.is_platform_admin() then
    new.status := old.status;
    new.plan := old.plan;
    new.plan_renews_at := old.plan_renews_at;
    new.is_demo := old.is_demo;
    new.created_by := old.created_by;
  end if;
  return new;
end;
$$;

create trigger pharmacies_protect before update on public.pharmacies
  for each row execute function private.protect_pharmacy_columns();

-- ===== FILE: supabase/migrations/20261114000002_inventory.sql =====
-- ============================================================================
-- PharmaTrack Pro — 002 Catalogue, batches, suppliers, customers, stock ledger
--
-- Stock lives on medicine_batches (one row per product × branch × batch no).
-- products carry catalogue data only. Every quantity change on a batch is
-- written to stock_movements by the RPCs in migration 004, never directly.
-- ============================================================================

create type public.stock_movement_type as enum (
  'opening', 'purchase', 'sale', 'sale_return', 'sale_cancel',
  'adjustment', 'damage', 'expired_writeoff', 'transfer'
);

-- ---------------------------------------------------------------------------
-- Suppliers
-- ---------------------------------------------------------------------------
create table public.suppliers (
  id                 uuid primary key default gen_random_uuid(),
  pharmacy_id        uuid not null references public.pharmacies (id) on delete cascade,
  name               text not null check (length(trim(name)) between 2 and 160),
  contact_person     text,
  phone              text,
  email              text,
  gstin              text check (gstin is null or gstin ~ '^[0-9A-Z]{15}$'),
  drug_license_no    text,
  address            text,
  payment_terms_days int not null default 30 check (payment_terms_days between 0 and 365),
  notes              text,
  is_active          boolean not null default true,
  is_demo            boolean not null default false,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
create index suppliers_pharmacy_idx on public.suppliers (pharmacy_id, is_active);
create unique index suppliers_unique_name on public.suppliers (pharmacy_id, lower(name));
create trigger suppliers_touch before update on public.suppliers
  for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Products (catalogue)
-- ---------------------------------------------------------------------------
create table public.products (
  id                  uuid primary key default gen_random_uuid(),
  pharmacy_id         uuid not null references public.pharmacies (id) on delete cascade,
  name                text not null check (length(trim(name)) between 2 and 200),
  generic_name        text,
  composition         text,
  manufacturer        text,
  barcode             text check (barcode is null or barcode ~ '^[0-9A-Za-z\-\.]{4,64}$'),
  category            text not null default 'Tablet' check (category in (
                        'Tablet', 'Capsule', 'Syrup', 'Suspension', 'Injection', 'Drops',
                        'Ointment', 'Cream', 'Gel', 'Inhaler', 'Powder', 'Device',
                        'Surgical', 'Supplement', 'Personal Care', 'Other')),
  schedule            text not null default 'OTC' check (schedule in ('OTC', 'H', 'H1', 'X', 'G')),
  hsn_code            text,
  gst_rate            numeric(5,2) not null default 12 check (gst_rate in (0, 5, 12, 18, 28)),
  unit                text not null default 'strip',
  pack_size           int not null default 1 check (pack_size > 0),
  min_stock_level     int not null default 10 check (min_stock_level >= 0),
  rack_location       text,
  default_supplier_id uuid references public.suppliers (id) on delete set null,
  is_archived         boolean not null default false,
  is_demo             boolean not null default false,
  created_by          uuid references public.profiles (id) on delete set null,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index products_pharmacy_idx on public.products (pharmacy_id, is_archived);
create index products_name_idx on public.products (pharmacy_id, lower(name));
create index products_generic_idx on public.products (pharmacy_id, lower(generic_name));
create index products_supplier_idx on public.products (default_supplier_id);
create unique index products_unique_barcode on public.products (pharmacy_id, barcode)
  where barcode is not null and not is_archived;
create trigger products_touch before update on public.products
  for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Batches (the unit of stock)
-- ---------------------------------------------------------------------------
create table public.medicine_batches (
  id             uuid primary key default gen_random_uuid(),
  pharmacy_id    uuid not null references public.pharmacies (id) on delete cascade,
  branch_id      uuid not null references public.branches (id),
  product_id     uuid not null references public.products (id),
  supplier_id    uuid references public.suppliers (id) on delete set null,
  batch_no       text not null check (length(trim(batch_no)) between 1 and 40),
  mfg_date       date,
  expiry_date    date not null,
  purchase_price numeric(12,2) not null check (purchase_price >= 0),
  selling_price  numeric(12,2) not null check (selling_price >= 0),
  mrp            numeric(12,2) not null check (mrp > 0),
  quantity       int not null default 0 check (quantity >= 0),
  is_demo        boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint batch_price_le_mrp check (selling_price <= mrp),
  constraint batch_dates check (mfg_date is null or mfg_date < expiry_date),
  unique (branch_id, product_id, batch_no)
);
create index batches_pharmacy_idx on public.medicine_batches (pharmacy_id);
create index batches_product_fefo_idx on public.medicine_batches (product_id, branch_id, expiry_date)
  where quantity > 0;
create index batches_expiry_idx on public.medicine_batches (pharmacy_id, expiry_date) where quantity > 0;
create index batches_supplier_idx on public.medicine_batches (supplier_id);
create trigger batches_touch before update on public.medicine_batches
  for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Customers (kept minimal: only what a bill needs)
-- ---------------------------------------------------------------------------
create table public.customers (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  name        text not null check (length(trim(name)) between 1 and 120),
  phone       text,
  notes       text,
  is_demo     boolean not null default false,
  created_at  timestamptz not null default now()
);
create index customers_pharmacy_idx on public.customers (pharmacy_id);
create unique index customers_unique_phone on public.customers (pharmacy_id, phone) where phone is not null;

-- ---------------------------------------------------------------------------
-- Stock ledger (append-only)
-- ---------------------------------------------------------------------------
create table public.stock_movements (
  id              bigint generated always as identity primary key,
  pharmacy_id     uuid not null references public.pharmacies (id) on delete cascade,
  branch_id       uuid not null references public.branches (id),
  product_id      uuid not null references public.products (id),
  batch_id        uuid not null references public.medicine_batches (id),
  movement_type   public.stock_movement_type not null,
  quantity_change int not null check (quantity_change <> 0),
  balance_after   int not null check (balance_after >= 0),
  unit_cost       numeric(12,2),
  reference_type  text check (reference_type in ('purchase', 'sale', 'sale_return', 'adjustment', 'seed')),
  reference_id    uuid,
  reason          text,
  created_by      uuid references public.profiles (id) on delete set null,
  created_at      timestamptz not null default now()
);
create index stock_movements_pharmacy_time_idx on public.stock_movements (pharmacy_id, created_at desc);
create index stock_movements_product_idx on public.stock_movements (product_id, created_at desc);
create index stock_movements_batch_idx on public.stock_movements (batch_id);
create index stock_movements_branch_idx on public.stock_movements (branch_id);
create index stock_movements_reference_idx on public.stock_movements (reference_type, reference_id);
create index stock_movements_created_by_idx on public.stock_movements (created_by);

-- ---------------------------------------------------------------------------
-- Cross-tenant integrity: child rows must belong to the same pharmacy as the
-- rows they reference. Prevents a crafted insert pointing at another tenant's
-- product/branch even if it passed an RLS check on its own pharmacy_id.
-- ---------------------------------------------------------------------------
create or replace function private.assert_same_pharmacy()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'medicine_batches' then
    if not exists (select 1 from public.products where id = new.product_id and pharmacy_id = new.pharmacy_id)
       or not exists (select 1 from public.branches where id = new.branch_id and pharmacy_id = new.pharmacy_id)
       or (new.supplier_id is not null and not exists (
             select 1 from public.suppliers where id = new.supplier_id and pharmacy_id = new.pharmacy_id)) then
      raise exception 'Batch references belong to another pharmacy' using errcode = '42501';
    end if;
  elsif tg_table_name = 'products' then
    if new.default_supplier_id is not null and not exists (
         select 1 from public.suppliers where id = new.default_supplier_id and pharmacy_id = new.pharmacy_id) then
      raise exception 'Supplier belongs to another pharmacy' using errcode = '42501';
    end if;
  elsif tg_table_name = 'pharmacy_members' then
    if new.branch_id is not null and not exists (
         select 1 from public.branches where id = new.branch_id and pharmacy_id = new.pharmacy_id) then
      raise exception 'Branch belongs to another pharmacy' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

create trigger batches_same_pharmacy before insert or update on public.medicine_batches
  for each row execute function private.assert_same_pharmacy();
create trigger products_same_pharmacy before insert or update on public.products
  for each row execute function private.assert_same_pharmacy();
create trigger members_same_pharmacy before insert or update on public.pharmacy_members
  for each row execute function private.assert_same_pharmacy();

-- ---------------------------------------------------------------------------
-- Read model: per-product stock totals (respects RLS of the caller)
-- ---------------------------------------------------------------------------
create view public.product_stock with (security_invoker = true) as
select
  p.id                                    as product_id,
  p.pharmacy_id,
  b.branch_id,
  coalesce(sum(b.quantity), 0)::int                                         as total_quantity,
  coalesce(sum(b.quantity) filter (where b.expiry_date >= current_date), 0)::int as sellable_quantity,
  coalesce(sum(b.quantity) filter (where b.expiry_date < current_date), 0)::int  as expired_quantity,
  min(b.expiry_date) filter (where b.quantity > 0 and b.expiry_date >= current_date) as next_expiry,
  coalesce(sum(b.quantity * b.purchase_price), 0)::numeric(14,2)            as stock_value_cost,
  coalesce(sum(b.quantity * b.mrp), 0)::numeric(14,2)                       as stock_value_mrp,
  count(b.id) filter (where b.quantity > 0)::int                            as active_batches
from public.products p
left join public.medicine_batches b on b.product_id = p.id
where not p.is_archived
group by p.id, p.pharmacy_id, b.branch_id;

-- ===== FILE: supabase/migrations/20261114000003_transactions.sql =====
-- ============================================================================
-- PharmaTrack Pro — 003 Purchases, sales, returns, notifications, audit
--
-- Header/line tables only. All writes go through the SECURITY DEFINER RPCs in
-- migration 004 so that stock, money and audit rows change in one transaction.
-- ============================================================================

create type public.payment_method as enum ('cash', 'upi', 'card', 'credit');
create type public.sale_status as enum ('completed', 'partially_returned', 'returned', 'cancelled');
create type public.payment_status as enum ('unpaid', 'partial', 'paid');

-- ---------------------------------------------------------------------------
-- Gap-free document numbering per pharmacy, kind and financial year.
-- ---------------------------------------------------------------------------
create table public.document_sequences (
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  kind        text not null check (kind in ('sale', 'return', 'purchase')),
  fy          text not null,               -- e.g. '2026-27'
  last_value  int not null default 0,
  primary key (pharmacy_id, kind, fy)
);

-- ---------------------------------------------------------------------------
-- Purchases (stock receiving from suppliers)
-- ---------------------------------------------------------------------------
create table public.purchases (
  id               uuid primary key default gen_random_uuid(),
  pharmacy_id      uuid not null references public.pharmacies (id) on delete cascade,
  branch_id        uuid not null references public.branches (id),
  supplier_id      uuid not null references public.suppliers (id),
  reference_no     text not null,                 -- internal GRN number
  supplier_invoice_no text not null check (length(trim(supplier_invoice_no)) between 1 and 60),
  invoice_date     date not null,
  due_date         date,
  subtotal         numeric(12,2) not null check (subtotal >= 0),
  discount_amount  numeric(12,2) not null default 0 check (discount_amount >= 0),
  tax_amount       numeric(12,2) not null default 0 check (tax_amount >= 0),
  total_amount     numeric(12,2) not null check (total_amount >= 0),
  amount_paid      numeric(12,2) not null default 0 check (amount_paid >= 0),
  payment_status   public.payment_status not null default 'unpaid',
  invoice_file_path text,                         -- Supabase Storage: purchase-invoices/
  notes            text,
  is_demo          boolean not null default false,
  created_by       uuid references public.profiles (id) on delete set null,
  created_at       timestamptz not null default now(),
  constraint purchase_paid_le_total check (amount_paid <= total_amount),
  unique (pharmacy_id, reference_no),
  unique (pharmacy_id, supplier_id, supplier_invoice_no)
);
create index purchases_pharmacy_time_idx on public.purchases (pharmacy_id, invoice_date desc);
create index purchases_supplier_idx on public.purchases (supplier_id);
create index purchases_branch_idx on public.purchases (branch_id);
create index purchases_created_by_idx on public.purchases (created_by);
create index purchases_outstanding_idx on public.purchases (pharmacy_id, supplier_id) where payment_status <> 'paid';

create table public.purchase_items (
  id             uuid primary key default gen_random_uuid(),
  purchase_id    uuid not null references public.purchases (id) on delete cascade,
  pharmacy_id    uuid not null references public.pharmacies (id) on delete cascade,
  product_id     uuid not null references public.products (id),
  batch_id       uuid not null references public.medicine_batches (id),
  batch_no       text not null,
  mfg_date       date,
  expiry_date    date not null,
  quantity       int not null check (quantity > 0),
  free_quantity  int not null default 0 check (free_quantity >= 0),
  purchase_price numeric(12,2) not null check (purchase_price >= 0),
  selling_price  numeric(12,2) not null check (selling_price >= 0),
  mrp            numeric(12,2) not null check (mrp > 0),
  gst_rate       numeric(5,2) not null default 12,
  tax_amount     numeric(12,2) not null default 0,
  line_total     numeric(12,2) not null check (line_total >= 0)
);
create index purchase_items_purchase_idx on public.purchase_items (purchase_id);
create index purchase_items_product_idx on public.purchase_items (product_id);
create index purchase_items_batch_idx on public.purchase_items (batch_id);
create index purchase_items_pharmacy_idx on public.purchase_items (pharmacy_id);

create table public.supplier_payments (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  supplier_id uuid not null references public.suppliers (id),
  purchase_id uuid references public.purchases (id),
  amount      numeric(12,2) not null check (amount > 0),
  method      public.payment_method not null,
  paid_on     date not null default current_date,
  reference   text,
  notes       text,
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);
create index supplier_payments_supplier_idx on public.supplier_payments (supplier_id);
create index supplier_payments_purchase_idx on public.supplier_payments (purchase_id);
create index supplier_payments_pharmacy_idx on public.supplier_payments (pharmacy_id, paid_on desc);
create index supplier_payments_created_by_idx on public.supplier_payments (created_by);

-- ---------------------------------------------------------------------------
-- Sales
-- ---------------------------------------------------------------------------
create table public.sales (
  id               uuid primary key default gen_random_uuid(),
  pharmacy_id      uuid not null references public.pharmacies (id) on delete cascade,
  branch_id        uuid not null references public.branches (id),
  invoice_no       text not null,
  customer_id      uuid references public.customers (id) on delete set null,
  customer_name    text,
  customer_phone   text,
  doctor_name      text,
  subtotal         numeric(12,2) not null check (subtotal >= 0),   -- sum of lines before bill discount
  discount_amount  numeric(12,2) not null default 0 check (discount_amount >= 0),
  taxable_amount   numeric(12,2) not null check (taxable_amount >= 0),
  tax_amount       numeric(12,2) not null check (tax_amount >= 0),
  round_off        numeric(6,2) not null default 0,
  total_amount     numeric(12,2) not null check (total_amount >= 0),
  refunded_amount  numeric(12,2) not null default 0 check (refunded_amount >= 0),
  payment_method   public.payment_method not null,
  status           public.sale_status not null default 'completed',
  idempotency_key  uuid not null,
  notes            text,
  is_demo          boolean not null default false,
  created_by       uuid references public.profiles (id) on delete set null,
  created_at       timestamptz not null default now(),
  cancelled_at     timestamptz,
  cancelled_by     uuid references public.profiles (id) on delete set null,
  cancel_reason    text,
  constraint sale_refund_le_total check (refunded_amount <= total_amount),
  unique (pharmacy_id, invoice_no),
  unique (pharmacy_id, idempotency_key)
);
create index sales_pharmacy_time_idx on public.sales (pharmacy_id, created_at desc);
create index sales_branch_time_idx on public.sales (branch_id, created_at desc);
create index sales_customer_idx on public.sales (customer_id);
create index sales_created_by_idx on public.sales (created_by);
create index sales_cancelled_by_idx on public.sales (cancelled_by);

create table public.sale_items (
  id                uuid primary key default gen_random_uuid(),
  sale_id           uuid not null references public.sales (id) on delete cascade,
  pharmacy_id       uuid not null references public.pharmacies (id) on delete cascade,
  product_id        uuid not null references public.products (id),
  batch_id          uuid not null references public.medicine_batches (id),
  product_name      text not null,          -- snapshot for invoices
  batch_no          text not null,
  expiry_date       date not null,
  quantity          int not null check (quantity > 0),
  returned_quantity int not null default 0 check (returned_quantity >= 0),
  unit_price        numeric(12,2) not null check (unit_price >= 0),
  mrp               numeric(12,2) not null,
  unit_cost         numeric(12,2) not null,  -- for margin reporting
  discount_pct      numeric(5,2) not null default 0 check (discount_pct between 0 and 100),
  gst_rate          numeric(5,2) not null,
  taxable_amount    numeric(12,2) not null,
  tax_amount        numeric(12,2) not null,
  line_total        numeric(12,2) not null check (line_total >= 0),
  constraint sale_item_returned_le_qty check (returned_quantity <= quantity)
);
create index sale_items_sale_idx on public.sale_items (sale_id);
create index sale_items_product_idx on public.sale_items (product_id);
create index sale_items_batch_idx on public.sale_items (batch_id);
create index sale_items_pharmacy_idx on public.sale_items (pharmacy_id);

create table public.sale_returns (
  id             uuid primary key default gen_random_uuid(),
  pharmacy_id    uuid not null references public.pharmacies (id) on delete cascade,
  sale_id        uuid not null references public.sales (id),
  return_no      text not null,
  reason         text not null check (reason in ('customer_request', 'wrong_item', 'damaged', 'expired', 'adverse_reaction', 'other')),
  notes          text,
  refund_amount  numeric(12,2) not null check (refund_amount >= 0),
  refund_method  public.payment_method not null,
  created_by     uuid references public.profiles (id) on delete set null,
  created_at     timestamptz not null default now(),
  unique (pharmacy_id, return_no)
);
create index sale_returns_sale_idx on public.sale_returns (sale_id);
create index sale_returns_pharmacy_time_idx on public.sale_returns (pharmacy_id, created_at desc);
create index sale_returns_created_by_idx on public.sale_returns (created_by);

create table public.sale_return_items (
  id            uuid primary key default gen_random_uuid(),
  return_id     uuid not null references public.sale_returns (id) on delete cascade,
  pharmacy_id   uuid not null references public.pharmacies (id) on delete cascade,
  sale_item_id  uuid not null references public.sale_items (id),
  quantity      int not null check (quantity > 0),
  restocked     boolean not null,
  refund_amount numeric(12,2) not null check (refund_amount >= 0)
);
create index sale_return_items_return_idx on public.sale_return_items (return_id);
create index sale_return_items_sale_item_idx on public.sale_return_items (sale_item_id);
create index sale_return_items_pharmacy_idx on public.sale_return_items (pharmacy_id);

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------
create table public.notifications (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  user_id     uuid references public.profiles (id) on delete cascade, -- null = whole pharmacy
  kind        text not null check (kind in ('expired', 'expiring', 'low_stock', 'out_of_stock', 'payment_due', 'system')),
  severity    text not null default 'info' check (severity in ('info', 'warning', 'critical')),
  title       text not null,
  body        text,
  link        text,
  dedupe_key  text,
  read_at     timestamptz,
  created_at  timestamptz not null default now()
);
create index notifications_pharmacy_time_idx on public.notifications (pharmacy_id, created_at desc);
create index notifications_user_idx on public.notifications (user_id);
create unique index notifications_dedupe on public.notifications (pharmacy_id, dedupe_key) where dedupe_key is not null;

-- ---------------------------------------------------------------------------
-- Audit log (append-only; written by RPCs and triggers)
-- ---------------------------------------------------------------------------
create table public.audit_logs (
  id          bigint generated always as identity primary key,
  pharmacy_id uuid references public.pharmacies (id) on delete cascade,
  actor_id    uuid references public.profiles (id) on delete set null,
  action      text not null,
  entity      text not null,
  entity_id   text,
  details     jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);
create index audit_logs_pharmacy_time_idx on public.audit_logs (pharmacy_id, created_at desc);
create index audit_logs_actor_idx on public.audit_logs (actor_id);

create or replace function private.audit(
  p_pharmacy_id uuid, p_action text, p_entity text, p_entity_id text, p_details jsonb default '{}'::jsonb
) returns void language sql security definer set search_path = '' as $$
  insert into public.audit_logs (pharmacy_id, actor_id, action, entity, entity_id, details)
  values (p_pharmacy_id, (select auth.uid()), p_action, p_entity, p_entity_id, coalesce(p_details, '{}'::jsonb));
$$;

-- Catalogue changes made directly through the API are audited by trigger.
create or replace function private.audit_row_change()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_row jsonb; v_old jsonb;
begin
  v_row := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_old := case when tg_op = 'UPDATE' then to_jsonb(old) else null end;
  -- Rows removed by a cascading tenant delete have no pharmacy left to log against.
  if not exists (select 1 from public.pharmacies where id = (v_row->>'pharmacy_id')::uuid) then
    return null;
  end if;
  perform private.audit(
    (v_row->>'pharmacy_id')::uuid, lower(tg_op), tg_table_name, v_row->>'id',
    case when tg_op = 'UPDATE' then
      (select coalesce(jsonb_object_agg(k, jsonb_build_object('from', v_old->k, 'to', v_row->k)), '{}'::jsonb)
         from jsonb_object_keys(v_row) k
        where k not in ('updated_at') and v_row->k is distinct from v_old->k)
    else v_row end
  );
  return null;
end;
$$;

create trigger products_audit after insert or update or delete on public.products
  for each row execute function private.audit_row_change();
create trigger suppliers_audit after insert or update or delete on public.suppliers
  for each row execute function private.audit_row_change();
create trigger members_audit after insert or update or delete on public.pharmacy_members
  for each row execute function private.audit_row_change();
create trigger branches_audit after insert or update or delete on public.branches
  for each row execute function private.audit_row_change();

-- ---------------------------------------------------------------------------
-- AI usage log (no prompt content stored — only metadata for quotas/billing)
-- ---------------------------------------------------------------------------
create table public.ai_requests (
  id            bigint generated always as identity primary key,
  pharmacy_id   uuid not null references public.pharmacies (id) on delete cascade,
  user_id       uuid references public.profiles (id) on delete set null,
  feature       text not null,
  status        text not null check (status in ('ok', 'error', 'rejected')),
  input_tokens  int,
  output_tokens int,
  created_at    timestamptz not null default now()
);
create index ai_requests_pharmacy_time_idx on public.ai_requests (pharmacy_id, created_at desc);
create index ai_requests_user_idx on public.ai_requests (user_id);

-- ===== FILE: supabase/migrations/20261114000004_workflows.sql =====
-- ============================================================================
-- PharmaTrack Pro — 004 Transactional workflows (RPCs)
--
-- Every function here runs in a single transaction, checks the caller's role
-- with private.require_role(), locks the batch rows it touches (FOR UPDATE),
-- writes stock_movements + audit_logs, and never trusts client-side prices.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Guards
-- ---------------------------------------------------------------------------

-- Batch quantity may only change inside these RPCs (which run as the owner
-- role), never through a direct PATCH from the API.
create or replace function private.guard_batch_quantity()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.quantity is distinct from old.quantity
          or new.product_id is distinct from old.product_id
          or new.branch_id is distinct from old.branch_id
          or new.pharmacy_id is distinct from old.pharmacy_id) then
    raise exception 'Stock quantity can only change through purchases, sales, returns or adjustments'
      using errcode = '42501';
  end if;
  return new;
end;
$$;
create trigger batches_guard_quantity before update on public.medicine_batches
  for each row execute function private.guard_batch_quantity();

-- A pharmacy must always keep at least one active owner.
create or replace function private.keep_an_owner()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_pharmacy uuid := coalesce(old.pharmacy_id, new.pharmacy_id);
begin
  if old.role = 'owner' and old.is_active
     and (tg_op = 'DELETE' or new.role <> 'owner' or not new.is_active)
     and exists (select 1 from public.pharmacies where id = v_pharmacy)
     and not exists (
       select 1 from public.pharmacy_members
        where pharmacy_id = v_pharmacy and role = 'owner' and is_active and id <> old.id) then
    raise exception 'A pharmacy must keep at least one active owner' using errcode = '23514';
  end if;
  return coalesce(new, old);
end;
$$;
create trigger members_keep_owner before update or delete on public.pharmacy_members
  for each row execute function private.keep_an_owner();

-- Staff restricted to one branch cannot transact on another.
create or replace function private.require_branch(p_pharmacy_id uuid, p_branch_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_member_branch uuid;
begin
  if not exists (select 1 from public.branches
                  where id = p_branch_id and pharmacy_id = p_pharmacy_id and is_active) then
    raise exception 'Branch not found' using errcode = 'P0002';
  end if;
  select branch_id into v_member_branch from public.pharmacy_members
   where pharmacy_id = p_pharmacy_id and user_id = (select auth.uid());
  if v_member_branch is not null and v_member_branch <> p_branch_id then
    raise exception 'You are assigned to a different branch' using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function private.financial_year(p_date date default current_date)
returns text language sql immutable set search_path = '' as $$
  select case when extract(month from p_date) >= 4
    then extract(year from p_date)::int || '-' || lpad(((extract(year from p_date)::int + 1) % 100)::text, 2, '0')
    else (extract(year from p_date)::int - 1) || '-' || lpad((extract(year from p_date)::int % 100)::text, 2, '0')
  end;
$$;

create or replace function private.next_document_no(p_pharmacy_id uuid, p_kind text, p_prefix text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_fy text := private.financial_year(); v_next int;
begin
  insert into public.document_sequences as s (pharmacy_id, kind, fy, last_value)
  values (p_pharmacy_id, p_kind, v_fy, 1)
  on conflict (pharmacy_id, kind, fy) do update set last_value = s.last_value + 1
  returning last_value into v_next;
  return p_prefix || '/' || v_fy || '/' || lpad(v_next::text, 5, '0');
end;
$$;

create or replace function private.setting(p_pharmacy_id uuid, p_key text)
returns text language sql stable security definer set search_path = '' as $$
  select settings->>p_key from public.pharmacies where id = p_pharmacy_id;
$$;

create or replace function private.record_movement(
  p_batch public.medicine_batches, p_type public.stock_movement_type, p_change int,
  p_ref_type text, p_ref_id uuid, p_reason text default null
) returns void language sql security definer set search_path = '' as $$
  insert into public.stock_movements
    (pharmacy_id, branch_id, product_id, batch_id, movement_type, quantity_change,
     balance_after, unit_cost, reference_type, reference_id, reason, created_by)
  values
    (p_batch.pharmacy_id, p_batch.branch_id, p_batch.product_id, p_batch.id, p_type, p_change,
     p_batch.quantity, p_batch.purchase_price, p_ref_type, p_ref_id, p_reason, (select auth.uid()));
$$;

-- ---------------------------------------------------------------------------
-- Onboarding: create a pharmacy with a default branch and the caller as owner
-- ---------------------------------------------------------------------------
create or replace function public.create_pharmacy(
  p_name text, p_phone text default null, p_gstin text default null,
  p_address text default null, p_city text default null, p_state text default null,
  p_branch_name text default 'Main Store'
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_pharmacy uuid; v_branch uuid;
begin
  if v_uid is null then raise exception 'Not authenticated' using errcode = '28000'; end if;
  if (select count(*) from public.pharmacy_members where user_id = v_uid and role = 'owner') >= 5 then
    raise exception 'Pharmacy limit reached for this account' using errcode = '54000';
  end if;

  insert into public.pharmacies (name, phone, gstin, address, city, state, created_by)
  values (trim(p_name), nullif(trim(p_phone), ''), nullif(upper(trim(p_gstin)), ''),
          nullif(trim(p_address), ''), nullif(trim(p_city), ''), nullif(trim(p_state), ''), v_uid)
  returning id into v_pharmacy;

  insert into public.branches (pharmacy_id, name, address, phone, is_default)
  values (v_pharmacy, coalesce(nullif(trim(p_branch_name), ''), 'Main Store'), p_address, p_phone, true)
  returning id into v_branch;

  insert into public.pharmacy_members (pharmacy_id, user_id, role, invited_by)
  values (v_pharmacy, v_uid, 'owner', v_uid);

  perform private.audit(v_pharmacy, 'pharmacy.create', 'pharmacies', v_pharmacy::text,
                        jsonb_build_object('name', p_name));
  return v_pharmacy;
end;
$$;

-- ---------------------------------------------------------------------------
-- Add stock without a purchase (opening stock when onboarding)
-- ---------------------------------------------------------------------------
create or replace function public.add_opening_stock(
  p_product_id uuid, p_branch_id uuid, p_batch_no text, p_expiry_date date,
  p_quantity int, p_purchase_price numeric, p_selling_price numeric, p_mrp numeric,
  p_mfg_date date default null, p_supplier_id uuid default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_product public.products; v_batch public.medicine_batches;
begin
  select * into v_product from public.products where id = p_product_id and not is_archived;
  if not found then raise exception 'Product not found' using errcode = 'P0002'; end if;
  perform private.require_role(v_product.pharmacy_id, array['owner', 'manager', 'pharmacist']::public.member_role[]);
  perform private.require_branch(v_product.pharmacy_id, p_branch_id);
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantity must be greater than zero' using errcode = '22023';
  end if;
  if p_expiry_date <= current_date then
    raise exception 'Cannot add stock that is already expired' using errcode = '22023';
  end if;

  select * into v_batch from public.medicine_batches
   where branch_id = p_branch_id and product_id = p_product_id and batch_no = trim(p_batch_no)
   for update;

  if found then
    if v_batch.expiry_date <> p_expiry_date then
      raise exception 'Batch % already exists with expiry %', v_batch.batch_no, v_batch.expiry_date
        using errcode = '23505';
    end if;
    update public.medicine_batches
       set quantity = quantity + p_quantity, purchase_price = p_purchase_price,
           selling_price = p_selling_price, mrp = p_mrp
     where id = v_batch.id returning * into v_batch;
  else
    insert into public.medicine_batches
      (pharmacy_id, branch_id, product_id, supplier_id, batch_no, mfg_date, expiry_date,
       purchase_price, selling_price, mrp, quantity)
    values
      (v_product.pharmacy_id, p_branch_id, p_product_id, p_supplier_id, trim(p_batch_no), p_mfg_date,
       p_expiry_date, p_purchase_price, p_selling_price, p_mrp, p_quantity)
    returning * into v_batch;
  end if;

  perform private.record_movement(v_batch, 'opening', p_quantity, 'adjustment', v_batch.id, 'Opening stock');
  perform private.audit(v_product.pharmacy_id, 'stock.opening', 'medicine_batches', v_batch.id::text,
    jsonb_build_object('product', v_product.name, 'batch_no', v_batch.batch_no, 'quantity', p_quantity));
  return v_batch.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Manual stock adjustment (damage, write-off, count correction)
-- ---------------------------------------------------------------------------
create or replace function public.adjust_stock(
  p_batch_id uuid, p_quantity_change int, p_type public.stock_movement_type, p_reason text
) returns public.medicine_batches language plpgsql security definer set search_path = '' as $$
declare v_batch public.medicine_batches;
begin
  select * into v_batch from public.medicine_batches where id = p_batch_id for update;
  if not found then raise exception 'Batch not found' using errcode = 'P0002'; end if;
  perform private.require_role(v_batch.pharmacy_id, array['owner', 'manager', 'pharmacist']::public.member_role[]);
  perform private.require_branch(v_batch.pharmacy_id, v_batch.branch_id);

  if p_type not in ('adjustment', 'damage', 'expired_writeoff') then
    raise exception 'Invalid adjustment type' using errcode = '22023';
  end if;
  if p_quantity_change is null or p_quantity_change = 0 then
    raise exception 'Adjustment quantity cannot be zero' using errcode = '22023';
  end if;
  if p_type in ('damage', 'expired_writeoff') and p_quantity_change > 0 then
    raise exception 'Write-offs must reduce stock' using errcode = '22023';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 3 then
    raise exception 'A reason is required for stock adjustments' using errcode = '22023';
  end if;
  if v_batch.quantity + p_quantity_change < 0 then
    raise exception 'Only % units are in stock for batch %', v_batch.quantity, v_batch.batch_no
      using errcode = '22023';
  end if;

  update public.medicine_batches set quantity = quantity + p_quantity_change
   where id = p_batch_id returning * into v_batch;
  perform private.record_movement(v_batch, p_type, p_quantity_change, 'adjustment', v_batch.id, trim(p_reason));
  perform private.audit(v_batch.pharmacy_id, 'stock.adjust', 'medicine_batches', v_batch.id::text,
    jsonb_build_object('change', p_quantity_change, 'type', p_type, 'reason', p_reason));
  return v_batch;
end;
$$;

-- ---------------------------------------------------------------------------
-- Purchase receiving: creates/updates batches, ledger, payable
-- p_items: [{product_id, batch_no, expiry_date, mfg_date?, quantity, free_quantity?,
--            purchase_price, selling_price, mrp, gst_rate?}]
-- ---------------------------------------------------------------------------
create or replace function public.receive_purchase(
  p_pharmacy_id uuid, p_branch_id uuid, p_supplier_id uuid, p_supplier_invoice_no text,
  p_invoice_date date, p_items jsonb, p_amount_paid numeric default 0,
  p_payment_method public.payment_method default 'cash', p_due_date date default null,
  p_notes text default null, p_invoice_file_path text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_purchase public.purchases;
  v_product public.products;
  v_batch public.medicine_batches;
  v_item jsonb;
  v_qty int; v_free int; v_price numeric; v_sell numeric; v_mrp numeric; v_gst numeric;
  v_expiry date; v_batch_no text;
  v_subtotal numeric := 0; v_tax numeric := 0; v_line_tax numeric;
begin
  perform private.require_role(p_pharmacy_id, array['owner', 'manager', 'pharmacist']::public.member_role[]);
  perform private.require_branch(p_pharmacy_id, p_branch_id);

  if not exists (select 1 from public.suppliers where id = p_supplier_id and pharmacy_id = p_pharmacy_id) then
    raise exception 'Supplier not found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Add at least one item to the purchase' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 300 then
    raise exception 'A purchase can have at most 300 lines' using errcode = '22023';
  end if;
  if p_invoice_date > current_date then
    raise exception 'Invoice date cannot be in the future' using errcode = '22023';
  end if;
  if coalesce(p_amount_paid, 0) < 0 then
    raise exception 'Amount paid cannot be negative' using errcode = '22023';
  end if;

  insert into public.purchases
    (pharmacy_id, branch_id, supplier_id, reference_no, supplier_invoice_no, invoice_date, due_date,
     subtotal, tax_amount, total_amount, notes, invoice_file_path, created_by)
  values
    (p_pharmacy_id, p_branch_id, p_supplier_id, private.next_document_no(p_pharmacy_id, 'purchase', 'GRN'),
     trim(p_supplier_invoice_no), p_invoice_date,
     coalesce(p_due_date, p_invoice_date + (select payment_terms_days from public.suppliers where id = p_supplier_id)),
     0, 0, 0, p_notes, p_invoice_file_path, (select auth.uid()))
  returning * into v_purchase;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from public.products
     where id = (v_item->>'product_id')::uuid and pharmacy_id = p_pharmacy_id and not is_archived;
    if not found then raise exception 'Product not found in this pharmacy' using errcode = 'P0002'; end if;

    v_batch_no := nullif(trim(v_item->>'batch_no'), '');
    v_expiry := (v_item->>'expiry_date')::date;
    v_qty := (v_item->>'quantity')::int;
    v_free := coalesce((v_item->>'free_quantity')::int, 0);
    v_price := (v_item->>'purchase_price')::numeric;
    v_sell := (v_item->>'selling_price')::numeric;
    v_mrp := (v_item->>'mrp')::numeric;
    v_gst := coalesce((v_item->>'gst_rate')::numeric, v_product.gst_rate);

    if v_batch_no is null then raise exception 'Batch number is required for %', v_product.name using errcode = '22023'; end if;
    if v_expiry is null or v_expiry <= current_date then
      raise exception 'Batch % of % is expired or missing an expiry date', v_batch_no, v_product.name using errcode = '22023';
    end if;
    if v_qty is null or v_qty <= 0 or v_free < 0 then
      raise exception 'Invalid quantity for %', v_product.name using errcode = '22023';
    end if;
    if v_price is null or v_price < 0 or v_mrp is null or v_mrp <= 0 or v_sell is null or v_sell < 0 or v_sell > v_mrp then
      raise exception 'Invalid prices for % (selling price must not exceed MRP)', v_product.name using errcode = '22023';
    end if;

    select * into v_batch from public.medicine_batches
     where branch_id = p_branch_id and product_id = v_product.id and batch_no = v_batch_no
     for update;

    if found then
      if v_batch.expiry_date <> v_expiry then
        raise exception 'Batch % of % already exists with expiry %', v_batch_no, v_product.name, v_batch.expiry_date
          using errcode = '23505';
      end if;
      update public.medicine_batches
         set quantity = quantity + v_qty + v_free, purchase_price = v_price, selling_price = v_sell,
             mrp = v_mrp, supplier_id = p_supplier_id,
             mfg_date = coalesce((v_item->>'mfg_date')::date, mfg_date)
       where id = v_batch.id returning * into v_batch;
    else
      insert into public.medicine_batches
        (pharmacy_id, branch_id, product_id, supplier_id, batch_no, mfg_date, expiry_date,
         purchase_price, selling_price, mrp, quantity)
      values
        (p_pharmacy_id, p_branch_id, v_product.id, p_supplier_id, v_batch_no, (v_item->>'mfg_date')::date,
         v_expiry, v_price, v_sell, v_mrp, v_qty + v_free)
      returning * into v_batch;
    end if;

    v_line_tax := round(v_qty * v_price * v_gst / 100, 2);
    insert into public.purchase_items
      (purchase_id, pharmacy_id, product_id, batch_id, batch_no, mfg_date, expiry_date, quantity,
       free_quantity, purchase_price, selling_price, mrp, gst_rate, tax_amount, line_total)
    values
      (v_purchase.id, p_pharmacy_id, v_product.id, v_batch.id, v_batch_no, (v_item->>'mfg_date')::date,
       v_expiry, v_qty, v_free, v_price, v_sell, v_mrp, v_gst, v_line_tax, round(v_qty * v_price, 2) + v_line_tax);

    v_subtotal := v_subtotal + round(v_qty * v_price, 2);
    v_tax := v_tax + v_line_tax;

    perform private.record_movement(v_batch, 'purchase', v_qty + v_free, 'purchase', v_purchase.id,
                                    'Invoice ' || p_supplier_invoice_no);

    if v_product.default_supplier_id is null then
      update public.products set default_supplier_id = p_supplier_id where id = v_product.id;
    end if;
  end loop;

  if coalesce(p_amount_paid, 0) > v_subtotal + v_tax then
    raise exception 'Amount paid exceeds the invoice total' using errcode = '22023';
  end if;

  update public.purchases
     set subtotal = v_subtotal, tax_amount = v_tax, total_amount = v_subtotal + v_tax,
         amount_paid = coalesce(p_amount_paid, 0),
         payment_status = case when coalesce(p_amount_paid, 0) = 0 then 'unpaid'::public.payment_status
                               when p_amount_paid >= v_subtotal + v_tax then 'paid'::public.payment_status
                               else 'partial'::public.payment_status end
   where id = v_purchase.id returning * into v_purchase;

  if coalesce(p_amount_paid, 0) > 0 then
    insert into public.supplier_payments (pharmacy_id, supplier_id, purchase_id, amount, method, paid_on, created_by)
    values (p_pharmacy_id, p_supplier_id, v_purchase.id, p_amount_paid, p_payment_method, p_invoice_date, (select auth.uid()));
  end if;

  perform private.audit(p_pharmacy_id, 'purchase.receive', 'purchases', v_purchase.id::text,
    jsonb_build_object('reference_no', v_purchase.reference_no, 'supplier_invoice_no', p_supplier_invoice_no,
                       'total', v_purchase.total_amount, 'lines', jsonb_array_length(p_items)));
  return to_jsonb(v_purchase);
end;
$$;

create or replace function public.record_supplier_payment(
  p_purchase_id uuid, p_amount numeric, p_method public.payment_method,
  p_reference text default null, p_notes text default null
) returns public.purchases language plpgsql security definer set search_path = '' as $$
declare v_purchase public.purchases;
begin
  select * into v_purchase from public.purchases where id = p_purchase_id for update;
  if not found then raise exception 'Purchase not found' using errcode = 'P0002'; end if;
  perform private.require_role(v_purchase.pharmacy_id, array['owner', 'manager']::public.member_role[]);
  if p_amount is null or p_amount <= 0 then
    raise exception 'Payment amount must be positive' using errcode = '22023';
  end if;
  if p_amount > v_purchase.total_amount - v_purchase.amount_paid then
    raise exception 'Payment exceeds the outstanding amount of %', v_purchase.total_amount - v_purchase.amount_paid
      using errcode = '22023';
  end if;

  insert into public.supplier_payments (pharmacy_id, supplier_id, purchase_id, amount, method, reference, notes, created_by)
  values (v_purchase.pharmacy_id, v_purchase.supplier_id, p_purchase_id, p_amount, p_method, p_reference, p_notes, (select auth.uid()));

  update public.purchases
     set amount_paid = amount_paid + p_amount,
         payment_status = case when amount_paid + p_amount >= total_amount then 'paid'::public.payment_status
                               else 'partial'::public.payment_status end
   where id = p_purchase_id returning * into v_purchase;

  perform private.audit(v_purchase.pharmacy_id, 'purchase.payment', 'purchases', p_purchase_id::text,
                        jsonb_build_object('amount', p_amount, 'method', p_method));
  return v_purchase;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sale (POS checkout)
-- p_items: [{product_id, quantity, discount_pct?, batch_id?}]
--   * Prices come from the batch, never from the client.
--   * Without batch_id, stock is allocated FEFO across non-expired batches.
--   * Retrying with the same idempotency key returns the original sale.
-- ---------------------------------------------------------------------------
create or replace function public.create_sale(
  p_pharmacy_id uuid, p_branch_id uuid, p_items jsonb, p_payment_method public.payment_method,
  p_idempotency_key uuid, p_customer_name text default null, p_customer_phone text default null,
  p_doctor_name text default null, p_notes text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_role public.member_role;
  v_sale public.sales;
  v_existing uuid;
  v_item jsonb;
  v_product public.products;
  v_batch public.medicine_batches;
  v_remaining int; v_take int; v_disc numeric; v_max_disc numeric;
  v_gross numeric; v_line numeric; v_taxable numeric; v_inclusive boolean;
  v_subtotal numeric := 0; v_discount numeric := 0; v_taxable_sum numeric := 0; v_tax_sum numeric := 0;
  v_total numeric; v_customer uuid; v_prefix text;
begin
  v_role := private.require_role(p_pharmacy_id, array['owner', 'manager', 'pharmacist', 'cashier']::public.member_role[]);
  perform private.require_branch(p_pharmacy_id, p_branch_id);

  if p_idempotency_key is null then
    raise exception 'Missing idempotency key' using errcode = '22023';
  end if;
  select id into v_existing from public.sales where pharmacy_id = p_pharmacy_id and idempotency_key = p_idempotency_key;
  if found then return public.get_sale(v_existing); end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'The bill has no items' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) > 100 then
    raise exception 'A bill can have at most 100 lines' using errcode = '22023';
  end if;

  v_max_disc := case when v_role = 'cashier'
                     then private.setting(p_pharmacy_id, 'cashier_max_discount_pct')::numeric
                     else private.setting(p_pharmacy_id, 'max_discount_pct')::numeric end;
  v_inclusive := coalesce(private.setting(p_pharmacy_id, 'prices_include_tax')::boolean, true);
  v_prefix := coalesce(private.setting(p_pharmacy_id, 'invoice_prefix'), 'INV');

  if nullif(trim(p_customer_phone), '') is not null then
    insert into public.customers (pharmacy_id, name, phone)
    values (p_pharmacy_id, coalesce(nullif(trim(p_customer_name), ''), 'Walk-in'), trim(p_customer_phone))
    on conflict (pharmacy_id, phone) where phone is not null
      do update set name = coalesce(nullif(trim(excluded.name), 'Walk-in'), public.customers.name)
    returning id into v_customer;
  end if;

  begin
    insert into public.sales
      (pharmacy_id, branch_id, invoice_no, customer_id, customer_name, customer_phone, doctor_name,
       subtotal, discount_amount, taxable_amount, tax_amount, total_amount, payment_method,
       idempotency_key, notes, created_by)
    values
      (p_pharmacy_id, p_branch_id, private.next_document_no(p_pharmacy_id, 'sale', v_prefix), v_customer,
       nullif(trim(p_customer_name), ''), nullif(trim(p_customer_phone), ''), nullif(trim(p_doctor_name), ''),
       0, 0, 0, 0, 0, p_payment_method, p_idempotency_key, p_notes, (select auth.uid()))
    returning * into v_sale;
  exception when unique_violation then
    -- A concurrent request with the same key won the race.
    select id into v_existing from public.sales where pharmacy_id = p_pharmacy_id and idempotency_key = p_idempotency_key;
    if found then return public.get_sale(v_existing); end if;
    raise;
  end;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_product from public.products
     where id = (v_item->>'product_id')::uuid and pharmacy_id = p_pharmacy_id and not is_archived;
    if not found then raise exception 'Product not found in this pharmacy' using errcode = 'P0002'; end if;

    v_remaining := (v_item->>'quantity')::int;
    if v_remaining is null or v_remaining <= 0 or v_remaining > 10000 then
      raise exception 'Invalid quantity for %', v_product.name using errcode = '22023';
    end if;
    v_disc := coalesce((v_item->>'discount_pct')::numeric, 0);
    if v_disc < 0 or v_disc > v_max_disc then
      raise exception 'Discount on % exceeds your limit of %%%', v_product.name, v_max_disc using errcode = '42501';
    end if;

    for v_batch in
      select * from public.medicine_batches
       where product_id = v_product.id and branch_id = p_branch_id and quantity > 0
         and expiry_date >= current_date
         and (v_item->>'batch_id' is null or id = (v_item->>'batch_id')::uuid)
       order by expiry_date, created_at
       for update
    loop
      exit when v_remaining = 0;
      v_take := least(v_remaining, v_batch.quantity);

      update public.medicine_batches set quantity = quantity - v_take
       where id = v_batch.id returning * into v_batch;
      perform private.record_movement(v_batch, 'sale', -v_take, 'sale', v_sale.id, v_sale.invoice_no);

      v_gross := round(v_batch.selling_price * v_take, 2);
      v_line := round(v_gross * (1 - v_disc / 100), 2);
      if v_inclusive then
        v_taxable := round(v_line / (1 + v_product.gst_rate / 100), 2);
      else
        v_taxable := v_line;
        v_line := round(v_taxable * (1 + v_product.gst_rate / 100), 2);
      end if;

      insert into public.sale_items
        (sale_id, pharmacy_id, product_id, batch_id, product_name, batch_no, expiry_date, quantity,
         unit_price, mrp, unit_cost, discount_pct, gst_rate, taxable_amount, tax_amount, line_total)
      values
        (v_sale.id, p_pharmacy_id, v_product.id, v_batch.id, v_product.name, v_batch.batch_no, v_batch.expiry_date,
         v_take, v_batch.selling_price, v_batch.mrp, v_batch.purchase_price, v_disc, v_product.gst_rate,
         v_taxable, v_line - v_taxable, v_line);

      v_subtotal := v_subtotal + v_gross;
      v_discount := v_discount + (v_gross - round(v_gross * (1 - v_disc / 100), 2));
      v_taxable_sum := v_taxable_sum + v_taxable;
      v_tax_sum := v_tax_sum + (v_line - v_taxable);
      v_remaining := v_remaining - v_take;
    end loop;

    if v_remaining > 0 then
      raise exception 'Insufficient stock for %: % more unit(s) needed', v_product.name, v_remaining
        using errcode = '22023';
    end if;
  end loop;

  v_total := round(v_taxable_sum + v_tax_sum);
  update public.sales
     set subtotal = v_subtotal, discount_amount = v_discount, taxable_amount = v_taxable_sum,
         tax_amount = v_tax_sum, round_off = v_total - (v_taxable_sum + v_tax_sum), total_amount = v_total
   where id = v_sale.id returning * into v_sale;

  perform private.audit(p_pharmacy_id, 'sale.create', 'sales', v_sale.id::text,
    jsonb_build_object('invoice_no', v_sale.invoice_no, 'total', v_total, 'payment_method', p_payment_method));
  return public.get_sale(v_sale.id);
end;
$$;

-- Full sale document (header + items + returns) for invoices and history.
create or replace function public.get_sale(p_sale_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_sale public.sales; v_result jsonb;
begin
  select * into v_sale from public.sales where id = p_sale_id;
  if not found or not private.is_member(v_sale.pharmacy_id) then
    raise exception 'Sale not found' using errcode = 'P0002';
  end if;
  select to_jsonb(v_sale)
    || jsonb_build_object(
         'items', coalesce((select jsonb_agg(to_jsonb(i) order by i.product_name, i.expiry_date)
                              from public.sale_items i where i.sale_id = v_sale.id), '[]'::jsonb),
         'returns', coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at)
                                from public.sale_returns r where r.sale_id = v_sale.id), '[]'::jsonb),
         'created_by_name', (select full_name from public.profiles where id = v_sale.created_by),
         'pharmacy', (select jsonb_build_object('name', name, 'gstin', gstin, 'drug_license_no', drug_license_no,
                                                'phone', phone, 'address', address, 'city', city, 'state', state)
                        from public.pharmacies where id = v_sale.pharmacy_id),
         'branch', (select jsonb_build_object('name', name, 'address', address, 'phone', phone)
                      from public.branches where id = v_sale.branch_id))
    into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Returns: p_items [{sale_item_id, quantity, restock}]
-- ---------------------------------------------------------------------------
create or replace function public.process_return(
  p_sale_id uuid, p_items jsonb, p_reason text, p_refund_method public.payment_method,
  p_notes text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_sale public.sales; v_return public.sale_returns; v_si public.sale_items;
  v_batch public.medicine_batches; v_item jsonb; v_qty int; v_restock boolean;
  v_refund numeric; v_total_refund numeric := 0; v_all_returned boolean;
begin
  select * into v_sale from public.sales where id = p_sale_id for update;
  if not found then raise exception 'Sale not found' using errcode = 'P0002'; end if;
  perform private.require_role(v_sale.pharmacy_id, array['owner', 'manager', 'pharmacist']::public.member_role[]);
  if v_sale.status = 'cancelled' then raise exception 'This sale was cancelled' using errcode = '22023'; end if;
  if v_sale.status = 'returned' then raise exception 'This sale has already been fully returned' using errcode = '22023'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Select at least one item to return' using errcode = '22023';
  end if;

  insert into public.sale_returns (pharmacy_id, sale_id, return_no, reason, notes, refund_amount, refund_method, created_by)
  values (v_sale.pharmacy_id, v_sale.id, private.next_document_no(v_sale.pharmacy_id, 'return', 'RET'),
          p_reason, p_notes, 0, p_refund_method, (select auth.uid()))
  returning * into v_return;

  for v_item in select * from jsonb_array_elements(p_items) loop
    select * into v_si from public.sale_items
     where id = (v_item->>'sale_item_id')::uuid and sale_id = v_sale.id for update;
    if not found then raise exception 'Item does not belong to this sale' using errcode = 'P0002'; end if;

    v_qty := (v_item->>'quantity')::int;
    if v_qty is null or v_qty <= 0 or v_qty > v_si.quantity - v_si.returned_quantity then
      raise exception 'Can return at most % unit(s) of %', v_si.quantity - v_si.returned_quantity, v_si.product_name
        using errcode = '22023';
    end if;

    select * into v_batch from public.medicine_batches where id = v_si.batch_id for update;
    -- Never put expired, damaged or reaction-linked stock back on the shelf.
    v_restock := coalesce((v_item->>'restock')::boolean, true)
                 and v_batch.expiry_date >= current_date
                 and p_reason not in ('damaged', 'expired', 'adverse_reaction');

    v_refund := round(v_si.line_total * v_qty / v_si.quantity, 2);
    update public.sale_items set returned_quantity = returned_quantity + v_qty where id = v_si.id;

    if v_restock then
      update public.medicine_batches set quantity = quantity + v_qty where id = v_batch.id returning * into v_batch;
      perform private.record_movement(v_batch, 'sale_return', v_qty, 'sale_return', v_return.id, v_return.return_no);
    end if;

    insert into public.sale_return_items (return_id, pharmacy_id, sale_item_id, quantity, restocked, refund_amount)
    values (v_return.id, v_sale.pharmacy_id, v_si.id, v_qty, v_restock, v_refund);
    v_total_refund := v_total_refund + v_refund;
  end loop;

  v_total_refund := least(v_total_refund, v_sale.total_amount - v_sale.refunded_amount);
  select bool_and(returned_quantity = quantity) into v_all_returned from public.sale_items where sale_id = v_sale.id;
  if v_all_returned then v_total_refund := v_sale.total_amount - v_sale.refunded_amount; end if;

  update public.sale_returns set refund_amount = v_total_refund where id = v_return.id returning * into v_return;
  update public.sales
     set refunded_amount = refunded_amount + v_total_refund,
         status = case when v_all_returned then 'returned'::public.sale_status
                       else 'partially_returned'::public.sale_status end
   where id = v_sale.id;

  perform private.audit(v_sale.pharmacy_id, 'sale.return', 'sale_returns', v_return.id::text,
    jsonb_build_object('invoice_no', v_sale.invoice_no, 'return_no', v_return.return_no,
                       'refund', v_total_refund, 'reason', p_reason));
  return to_jsonb(v_return);
end;
$$;

-- ---------------------------------------------------------------------------
-- Cancel (void) a sale: managers/owners only; restores all unreturned stock.
-- ---------------------------------------------------------------------------
create or replace function public.cancel_sale(p_sale_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_sale public.sales; v_si public.sale_items; v_batch public.medicine_batches; v_qty int;
begin
  select * into v_sale from public.sales where id = p_sale_id for update;
  if not found then raise exception 'Sale not found' using errcode = 'P0002'; end if;
  perform private.require_role(v_sale.pharmacy_id, array['owner', 'manager']::public.member_role[]);
  if v_sale.status <> 'completed' then
    raise exception 'Only sales without returns can be cancelled (status: %)', v_sale.status using errcode = '22023';
  end if;
  if coalesce(length(trim(p_reason)), 0) < 3 then
    raise exception 'A cancellation reason is required' using errcode = '22023';
  end if;

  for v_si in select * from public.sale_items where sale_id = p_sale_id for update loop
    v_qty := v_si.quantity - v_si.returned_quantity;
    if v_qty > 0 then
      update public.medicine_batches set quantity = quantity + v_qty where id = v_si.batch_id returning * into v_batch;
      perform private.record_movement(v_batch, 'sale_cancel', v_qty, 'sale', v_sale.id, 'Cancelled ' || v_sale.invoice_no);
    end if;
  end loop;

  update public.sales
     set status = 'cancelled', cancelled_at = now(), cancelled_by = (select auth.uid()),
         cancel_reason = trim(p_reason), refunded_amount = total_amount
   where id = p_sale_id;

  perform private.audit(v_sale.pharmacy_id, 'sale.cancel', 'sales', p_sale_id::text,
                        jsonb_build_object('invoice_no', v_sale.invoice_no, 'reason', p_reason));
  return public.get_sale(p_sale_id);
end;
$$;

-- ===== FILE: supabase/migrations/20261114000005_rls.sql =====
-- ============================================================================
-- PharmaTrack Pro — 005 Row Level Security
--
-- Role matrix (pharmacy scope):
--                         owner  manager  pharmacist  cashier
--   pharmacy settings      RW      R         R          R
--   branches / staff       RW      R         R          R
--   products, suppliers    RW      RW        RW         R
--   batch prices           RW      RW        RW         R
--   stock ledger           R       R         R          -
--   purchases & payables   R*      R*        R*         -      (*writes via RPC)
--   sales                  R       R         R          own    (writes via RPC)
--   audit log              R       R         -          -
-- Stock quantities, sales, purchases and returns are only written by RPCs.
-- ============================================================================

alter table public.profiles           enable row level security;
alter table public.pharmacies         enable row level security;
alter table public.branches           enable row level security;
alter table public.pharmacy_members   enable row level security;
alter table public.suppliers          enable row level security;
alter table public.products           enable row level security;
alter table public.medicine_batches   enable row level security;
alter table public.customers          enable row level security;
alter table public.stock_movements    enable row level security;
alter table public.document_sequences enable row level security;
alter table public.purchases          enable row level security;
alter table public.purchase_items     enable row level security;
alter table public.supplier_payments  enable row level security;
alter table public.sales              enable row level security;
alter table public.sale_items         enable row level security;
alter table public.sale_returns       enable row level security;
alter table public.sale_return_items  enable row level security;
alter table public.notifications      enable row level security;
alter table public.audit_logs         enable row level security;
alter table public.ai_requests        enable row level security;

-- Anonymous users get nothing from the data API.
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated, service_role;
alter default privileges in schema public revoke execute on functions from anon, public;

-- Ledger-type tables are never written by clients.
revoke insert, update, delete on public.stock_movements, public.document_sequences,
  public.purchases, public.purchase_items, public.supplier_payments, public.sales,
  public.sale_items, public.sale_returns, public.sale_return_items, public.audit_logs,
  public.ai_requests from authenticated;
revoke insert, delete on public.medicine_batches from authenticated;

-- Shared-pharmacy check for reading co-workers' profiles.
create or replace function private.shares_pharmacy(p_user_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.pharmacy_members me
    join public.pharmacy_members them on them.pharmacy_id = me.pharmacy_id
    where me.user_id = (select auth.uid()) and me.is_active and them.user_id = p_user_id);
$$;
grant execute on function private.shares_pharmacy(uuid) to authenticated;

-- Profiles ------------------------------------------------------------------
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or private.shares_pharmacy(id) or private.is_platform_admin());
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Pharmacies ----------------------------------------------------------------
create policy pharmacies_select on public.pharmacies for select to authenticated
  using (private.is_member(id) or private.is_platform_admin());
create policy pharmacies_update on public.pharmacies for update to authenticated
  using (private.has_role(id, '{owner}') or private.is_platform_admin())
  with check (private.has_role(id, '{owner}') or private.is_platform_admin());

-- Branches ------------------------------------------------------------------
create policy branches_select on public.branches for select to authenticated
  using (private.is_member(pharmacy_id));
create policy branches_insert on public.branches for insert to authenticated
  with check (private.has_role(pharmacy_id, '{owner}'));
create policy branches_update on public.branches for update to authenticated
  using (private.has_role(pharmacy_id, '{owner}')) with check (private.has_role(pharmacy_id, '{owner}'));

-- Members -------------------------------------------------------------------
create policy members_select on public.pharmacy_members for select to authenticated
  using (private.is_member(pharmacy_id) or user_id = (select auth.uid()));
create policy members_update on public.pharmacy_members for update to authenticated
  using (private.has_role(pharmacy_id, '{owner}')) with check (private.has_role(pharmacy_id, '{owner}'));
create policy members_delete on public.pharmacy_members for delete to authenticated
  using (private.has_role(pharmacy_id, '{owner}') and user_id <> (select auth.uid()));
-- Inserts happen in the backend (service role) after the owner check, because
-- inviting a user requires the Auth admin API.

-- Suppliers -----------------------------------------------------------------
create policy suppliers_select on public.suppliers for select to authenticated
  using (private.is_member(pharmacy_id));
create policy suppliers_insert on public.suppliers for insert to authenticated
  with check (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy suppliers_update on public.suppliers for update to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'))
  with check (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy suppliers_delete on public.suppliers for delete to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}'));

-- Products ------------------------------------------------------------------
create policy products_select on public.products for select to authenticated
  using (private.is_member(pharmacy_id));
create policy products_insert on public.products for insert to authenticated
  with check (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy products_update on public.products for update to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'))
  with check (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy products_delete on public.products for delete to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}'));

-- Batches (quantity guarded by trigger) -------------------------------------
create policy batches_select on public.medicine_batches for select to authenticated
  using (private.is_member(pharmacy_id));
create policy batches_update on public.medicine_batches for update to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'))
  with check (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));

-- Customers -----------------------------------------------------------------
create policy customers_select on public.customers for select to authenticated
  using (private.is_member(pharmacy_id));
create policy customers_insert on public.customers for insert to authenticated
  with check (private.is_member(pharmacy_id));
create policy customers_update on public.customers for update to authenticated
  using (private.is_member(pharmacy_id)) with check (private.is_member(pharmacy_id));

-- Ledger / documents (read-only) --------------------------------------------
create policy movements_select on public.stock_movements for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));

create policy purchases_select on public.purchases for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy purchase_items_select on public.purchase_items for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}'));
create policy supplier_payments_select on public.supplier_payments for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}'));

create policy sales_select on public.sales for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager,pharmacist}')
         or (private.has_role(pharmacy_id, '{cashier}') and created_by = (select auth.uid())));
create policy sale_items_select on public.sale_items for select to authenticated
  using (exists (select 1 from public.sales s where s.id = sale_id));
create policy sale_returns_select on public.sale_returns for select to authenticated
  using (exists (select 1 from public.sales s where s.id = sale_id));
create policy sale_return_items_select on public.sale_return_items for select to authenticated
  using (exists (select 1 from public.sale_returns r where r.id = return_id));

-- Notifications ---------------------------------------------------------------
create policy notifications_select on public.notifications for select to authenticated
  using (private.is_member(pharmacy_id) and (user_id is null or user_id = (select auth.uid())));
create policy notifications_update on public.notifications for update to authenticated
  using (private.is_member(pharmacy_id) and (user_id is null or user_id = (select auth.uid())))
  with check (private.is_member(pharmacy_id));
revoke update on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;

-- Audit & AI usage ------------------------------------------------------------
create policy audit_select on public.audit_logs for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}') or private.is_platform_admin());
create policy ai_requests_select on public.ai_requests for select to authenticated
  using (private.has_role(pharmacy_id, '{owner}'));

-- ===== FILE: supabase/migrations/20261114000006_insights.sql =====
-- ============================================================================
-- PharmaTrack Pro — 006 Read models: dashboard, inventory, alerts, reports,
-- barcode lookup, and the deterministic analytics used by the AI assistant.
-- All numbers are computed from live rows; nothing is cached or invented.
-- ============================================================================

-- Net units sold per product over a window (sales minus returns, excl. cancelled).
create or replace function private.units_sold(p_pharmacy_id uuid, p_branch_id uuid, p_since timestamptz)
returns table (product_id uuid, units int, revenue numeric) language sql stable security definer set search_path = '' as $$
  select i.product_id,
         sum(i.quantity - i.returned_quantity)::int,
         sum(round(i.line_total * (i.quantity - i.returned_quantity) / i.quantity, 2))
    from public.sale_items i
    join public.sales s on s.id = i.sale_id
   where s.pharmacy_id = p_pharmacy_id
     and (p_branch_id is null or s.branch_id = p_branch_id)
     and s.status <> 'cancelled'
     and s.created_at >= p_since
   group by i.product_id;
$$;

-- ---------------------------------------------------------------------------
-- Inventory list with stock status (search, filter, paginate)
-- ---------------------------------------------------------------------------
create or replace function public.inventory_list(
  p_pharmacy_id uuid, p_branch_id uuid default null, p_search text default null,
  p_category text default null, p_status text default 'all',
  p_limit int default 50, p_offset int default 0
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_warn int; v_result jsonb;
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist,cashier}');
  v_warn := private.setting(p_pharmacy_id, 'expiry_warning_days')::int;

  with stock as (
    select p.*,
           coalesce(sum(b.quantity) filter (where b.expiry_date >= current_date), 0)::int as sellable_qty,
           coalesce(sum(b.quantity) filter (where b.expiry_date < current_date), 0)::int as expired_qty,
           min(b.expiry_date) filter (where b.quantity > 0 and b.expiry_date >= current_date) as next_expiry,
           coalesce(sum(b.quantity * b.purchase_price), 0)::numeric(14,2) as stock_value,
           max(b.mrp) filter (where b.quantity > 0) as current_mrp,
           (array_agg(b.selling_price order by b.expiry_date) filter (where b.quantity > 0 and b.expiry_date >= current_date))[1] as current_price,
           count(b.id) filter (where b.quantity > 0)::int as batch_count,
           (select s.name from public.suppliers s where s.id = p.default_supplier_id) as supplier_name
      from public.products p
      left join public.medicine_batches b
        on b.product_id = p.id and (p_branch_id is null or b.branch_id = p_branch_id)
     where p.pharmacy_id = p_pharmacy_id and not p.is_archived
       and (p_category is null or p.category = p_category)
       and (p_search is null or p_search = ''
            or p.name ilike '%' || p_search || '%' or p.generic_name ilike '%' || p_search || '%'
            or p.composition ilike '%' || p_search || '%' or p.manufacturer ilike '%' || p_search || '%'
            or p.barcode = p_search)
     group by p.id
  ), classified as (
    select s.*,
           case when s.sellable_qty = 0 then 'out_of_stock'
                when s.sellable_qty <= s.min_stock_level then 'low_stock'
                else 'in_stock' end as stock_status,
           (s.next_expiry is not null and s.next_expiry <= current_date + v_warn) as expiring_soon,
           (s.expired_qty > 0) as has_expired
      from stock s
  ), filtered as (
    select * from classified c
     where p_status = 'all'
        or (p_status = 'low' and c.stock_status = 'low_stock')
        or (p_status = 'out' and c.stock_status = 'out_of_stock')
        or (p_status = 'expiring' and c.expiring_soon)
        or (p_status = 'expired' and c.has_expired)
  )
  select jsonb_build_object(
    'total', (select count(*) from filtered),
    'rows', coalesce((select jsonb_agg(to_jsonb(f) order by lower(f.name))
                        from (select * from filtered order by lower(name)
                               limit least(greatest(p_limit, 1), 200) offset greatest(p_offset, 0)) f), '[]'::jsonb))
    into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Barcode / code lookup for POS and receiving
-- ---------------------------------------------------------------------------
create or replace function public.lookup_barcode(p_pharmacy_id uuid, p_code text, p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_product public.products;
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist,cashier}');
  select * into v_product from public.products
   where pharmacy_id = p_pharmacy_id and not is_archived and barcode = trim(p_code)
   limit 1;
  if not found then return null; end if;
  return to_jsonb(v_product) || jsonb_build_object(
    'batches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', b.id, 'batch_no', b.batch_no, 'expiry_date', b.expiry_date, 'quantity', b.quantity,
               'selling_price', b.selling_price, 'mrp', b.mrp, 'branch_id', b.branch_id)
             order by b.expiry_date)
        from public.medicine_batches b
       where b.product_id = v_product.id and b.quantity > 0 and b.expiry_date >= current_date
         and (p_branch_id is null or b.branch_id = p_branch_id)), '[]'::jsonb));
end;
$$;

-- POS search: products with sellable stock in a branch (name / generic / barcode)
create or replace function public.pos_search(p_pharmacy_id uuid, p_branch_id uuid, p_query text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist,cashier}');
  if coalesce(length(trim(p_query)), 0) < 2 then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(r order by r.rank, lower(r.name))
      from (
        select p.id, p.name, p.generic_name, p.manufacturer, p.barcode, p.category, p.schedule,
               p.gst_rate, p.unit, p.rack_location,
               coalesce(sum(b.quantity), 0)::int as available,
               (array_agg(b.selling_price order by b.expiry_date))[1] as price,
               (array_agg(b.mrp order by b.expiry_date))[1] as mrp,
               min(b.expiry_date) as next_expiry,
               case when p.barcode = trim(p_query) then 0
                    when p.name ilike trim(p_query) || '%' then 1 else 2 end as rank
          from public.products p
          left join public.medicine_batches b
            on b.product_id = p.id and b.branch_id = p_branch_id
           and b.quantity > 0 and b.expiry_date >= current_date
         where p.pharmacy_id = p_pharmacy_id and not p.is_archived
           and (p.name ilike '%' || trim(p_query) || '%' or p.generic_name ilike '%' || trim(p_query) || '%'
                or p.barcode = trim(p_query))
         group by p.id
         limit 20) r), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- Stock alerts (thresholds from pharmacy settings)
-- ---------------------------------------------------------------------------
create or replace function public.stock_alerts(p_pharmacy_id uuid, p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_warn int; v_crit int; v_slow int; v_dead int; v_result jsonb;
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  v_warn := private.setting(p_pharmacy_id, 'expiry_warning_days')::int;
  v_crit := private.setting(p_pharmacy_id, 'expiry_critical_days')::int;
  v_slow := private.setting(p_pharmacy_id, 'slow_moving_days')::int;
  v_dead := private.setting(p_pharmacy_id, 'dead_stock_days')::int;

  with batches as (
    select b.id, b.batch_no, b.expiry_date, b.quantity, b.purchase_price, b.mrp, b.branch_id,
           (b.expiry_date - current_date) as days_left,
           p.id as product_id, p.name, p.generic_name, p.rack_location,
           (b.quantity * b.purchase_price)::numeric(14,2) as value_at_cost
      from public.medicine_batches b join public.products p on p.id = b.product_id
     where b.pharmacy_id = p_pharmacy_id and b.quantity > 0 and not p.is_archived
       and (p_branch_id is null or b.branch_id = p_branch_id)
  ), product_totals as (
    select p.id as product_id, p.name, p.generic_name, p.min_stock_level, p.default_supplier_id,
           (select name from public.suppliers where id = p.default_supplier_id) as supplier_name,
           coalesce(sum(b.quantity) filter (where b.expiry_date >= current_date), 0)::int as sellable_qty,
           coalesce(sum(b.quantity * b.purchase_price) filter (where b.expiry_date >= current_date), 0)::numeric(14,2) as value_at_cost,
           (select max(s.created_at) from public.sale_items i join public.sales s on s.id = i.sale_id
             where i.product_id = p.id and s.status <> 'cancelled'
               and (p_branch_id is null or s.branch_id = p_branch_id)) as last_sold_at,
           min(b.created_at) as first_stocked_at
      from public.products p
      left join public.medicine_batches b on b.product_id = p.id and (p_branch_id is null or b.branch_id = p_branch_id)
     where p.pharmacy_id = p_pharmacy_id and not p.is_archived
     group by p.id
  )
  select jsonb_build_object(
    'thresholds', jsonb_build_object('warning_days', v_warn, 'critical_days', v_crit,
                                     'slow_moving_days', v_slow, 'dead_stock_days', v_dead),
    'expired', coalesce((select jsonb_agg(to_jsonb(b) order by b.expiry_date) from batches b where b.days_left < 0), '[]'),
    'expiring_critical', coalesce((select jsonb_agg(to_jsonb(b) order by b.expiry_date) from batches b
                                    where b.days_left between 0 and v_crit), '[]'),
    'expiring_warning', coalesce((select jsonb_agg(to_jsonb(b) order by b.expiry_date) from batches b
                                   where b.days_left > v_crit and b.days_left <= v_warn), '[]'),
    'out_of_stock', coalesce((select jsonb_agg(to_jsonb(t) order by t.name) from product_totals t
                               where t.sellable_qty = 0 and (t.last_sold_at is not null or t.first_stocked_at is not null)), '[]'),
    'low_stock', coalesce((select jsonb_agg(to_jsonb(t) order by t.sellable_qty::numeric / greatest(t.min_stock_level, 1))
                            from product_totals t where t.sellable_qty > 0 and t.sellable_qty <= t.min_stock_level), '[]'),
    'slow_moving', coalesce((select jsonb_agg(to_jsonb(t) order by t.value_at_cost desc) from product_totals t
                              where t.sellable_qty > 0
                                and coalesce(t.last_sold_at, t.first_stocked_at) < now() - make_interval(days => v_slow)
                                and coalesce(t.last_sold_at, t.first_stocked_at) >= now() - make_interval(days => v_dead)), '[]'),
    'dead_stock', coalesce((select jsonb_agg(to_jsonb(t) order by t.value_at_cost desc) from product_totals t
                             where t.sellable_qty > 0
                               and coalesce(t.last_sold_at, t.first_stocked_at) < now() - make_interval(days => v_dead)), '[]')
  ) into v_result;
  return v_result;
end;
$$;

-- Materialise alerts as deduplicated notifications. Safe to call repeatedly
-- (e.g. on app load, or nightly with pg_cron).
create or replace function public.refresh_alert_notifications(p_pharmacy_id uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare v_alerts jsonb; v_count int := 0; v_n int; v_week text := to_char(current_date, 'IYYY-IW');
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  v_alerts := public.stock_alerts(p_pharmacy_id, null);

  insert into public.notifications (pharmacy_id, kind, severity, title, body, link, dedupe_key)
  select p_pharmacy_id, 'expired', 'critical', (b->>'name') || ' batch ' || (b->>'batch_no') || ' has expired',
         (b->>'quantity') || ' unit(s) expired on ' || (b->>'expiry_date') || '. Remove from shelf and write off.',
         '/alerts?tab=expired', 'expired:' || (b->>'id')
    from jsonb_array_elements(v_alerts->'expired') b
  on conflict (pharmacy_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count; v_count := v_count + v_n;

  insert into public.notifications (pharmacy_id, kind, severity, title, body, link, dedupe_key)
  select p_pharmacy_id, 'expiring', 'warning', (b->>'name') || ' expires in ' || (b->>'days_left') || ' days',
         'Batch ' || (b->>'batch_no') || ': ' || (b->>'quantity') || ' unit(s) left.',
         '/alerts?tab=expiring', 'expiring:' || (b->>'id')
    from jsonb_array_elements(v_alerts->'expiring_critical') b
  on conflict (pharmacy_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count; v_count := v_count + v_n;

  insert into public.notifications (pharmacy_id, kind, severity, title, body, link, dedupe_key)
  select p_pharmacy_id, 'low_stock', 'warning', (t->>'name') || ' is running low',
         'Only ' || (t->>'sellable_qty') || ' left (minimum ' || (t->>'min_stock_level') || ').',
         '/alerts?tab=low', 'low:' || (t->>'product_id') || ':' || v_week
    from jsonb_array_elements(v_alerts->'low_stock') t
  on conflict (pharmacy_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count; v_count := v_count + v_n;

  insert into public.notifications (pharmacy_id, kind, severity, title, body, link, dedupe_key)
  select p_pharmacy_id, 'out_of_stock', 'critical', (t->>'name') || ' is out of stock', null,
         '/alerts?tab=out', 'out:' || (t->>'product_id') || ':' || v_week
    from jsonb_array_elements(v_alerts->'out_of_stock') t
  on conflict (pharmacy_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count; v_count := v_count + v_n;

  insert into public.notifications (pharmacy_id, kind, severity, title, body, link, dedupe_key)
  select p_pharmacy_id, 'payment_due', 'warning',
         'Payment due to ' || s.name, 'Invoice ' || pu.supplier_invoice_no || ': ₹' ||
         (pu.total_amount - pu.amount_paid) || ' due ' || pu.due_date,
         '/purchases/' || pu.id, 'due:' || pu.id
    from public.purchases pu join public.suppliers s on s.id = pu.supplier_id
   where pu.pharmacy_id = p_pharmacy_id and pu.payment_status <> 'paid' and pu.due_date <= current_date + 3
  on conflict (pharmacy_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count; v_count := v_count + v_n;

  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- Dashboard
-- ---------------------------------------------------------------------------
create or replace function public.dashboard_summary(
  p_pharmacy_id uuid, p_branch_id uuid default null, p_days int default 30
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_days int := least(greatest(coalesce(p_days, 30), 7), 365);
  v_since timestamptz := date_trunc('day', now()) - make_interval(days => v_days - 1);
  v_prev timestamptz := v_since - make_interval(days => v_days);
  v_warn int; v_result jsonb;
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  v_warn := private.setting(p_pharmacy_id, 'expiry_warning_days')::int;

  with s as (
    select * from public.sales
     where pharmacy_id = p_pharmacy_id and status <> 'cancelled'
       and (p_branch_id is null or branch_id = p_branch_id)
       and created_at >= v_prev
  ), items as (
    select i.*, s.created_at from public.sale_items i join s on s.id = i.sale_id where s.created_at >= v_since
  ), b as (
    select b.*, p.min_stock_level from public.medicine_batches b join public.products p on p.id = b.product_id
     where b.pharmacy_id = p_pharmacy_id and not p.is_archived
       and (p_branch_id is null or b.branch_id = p_branch_id)
  ), per_product as (
    select p.id, p.min_stock_level,
           coalesce(sum(b.quantity) filter (where b.expiry_date >= current_date), 0) as qty
      from public.products p
      left join public.medicine_batches b on b.product_id = p.id and (p_branch_id is null or b.branch_id = p_branch_id)
     where p.pharmacy_id = p_pharmacy_id and not p.is_archived
     group by p.id
  )
  select jsonb_build_object(
    'period_days', v_days,
    'today', jsonb_build_object(
      'revenue', coalesce((select sum(total_amount - refunded_amount) from s where created_at >= date_trunc('day', now())), 0),
      'bills', (select count(*) from s where created_at >= date_trunc('day', now()))),
    'period', jsonb_build_object(
      'revenue', coalesce((select sum(total_amount - refunded_amount) from s where created_at >= v_since), 0),
      'previous_revenue', coalesce((select sum(total_amount - refunded_amount) from s where created_at < v_since), 0),
      'bills', (select count(*) from s where created_at >= v_since),
      'gross_profit', coalesce((select sum(
          round(taxable_amount * (quantity - returned_quantity) / quantity, 2)
          - unit_cost * (quantity - returned_quantity)) from items), 0)),
    'stock', jsonb_build_object(
      'products', (select count(*) from per_product),
      'value_at_cost', coalesce((select sum(quantity * purchase_price) from b where expiry_date >= current_date), 0),
      'value_at_mrp', coalesce((select sum(quantity * mrp) from b where expiry_date >= current_date), 0),
      'low_stock', (select count(*) from per_product where qty > 0 and qty <= min_stock_level),
      'out_of_stock', (select count(*) from per_product where qty = 0),
      'expired_batches', (select count(*) from b where quantity > 0 and expiry_date < current_date),
      'expired_value', coalesce((select sum(quantity * purchase_price) from b where quantity > 0 and expiry_date < current_date), 0),
      'expiring_batches', (select count(*) from b where quantity > 0 and expiry_date between current_date and current_date + v_warn),
      'expiring_value', coalesce((select sum(quantity * purchase_price) from b
                                   where quantity > 0 and expiry_date between current_date and current_date + v_warn), 0)),
    'payables', coalesce((select sum(total_amount - amount_paid) from public.purchases
                           where pharmacy_id = p_pharmacy_id and payment_status <> 'paid'
                             and (p_branch_id is null or branch_id = p_branch_id)), 0),
    'trend', (select jsonb_agg(jsonb_build_object('date', d::date,
                       'revenue', coalesce((select sum(total_amount - refunded_amount) from s
                                             where created_at >= d and created_at < d + interval '1 day'), 0),
                       'bills', (select count(*) from s where created_at >= d and created_at < d + interval '1 day'))
                     order by d)
                from generate_series(v_since, date_trunc('day', now()), interval '1 day') d),
    'top_products', coalesce((select jsonb_agg(t) from (
        select product_name as name, sum(quantity - returned_quantity) as units,
               sum(round(line_total * (quantity - returned_quantity) / quantity, 2)) as revenue
          from items group by product_id, product_name
         having sum(quantity - returned_quantity) > 0
         order by 3 desc limit 6) t), '[]'),
    'payment_mix', coalesce((select jsonb_agg(t) from (
        select payment_method as method, count(*) as bills, sum(total_amount - refunded_amount) as amount
          from s where created_at >= v_since group by payment_method order by 3 desc) t), '[]'),
    'recent_sales', coalesce((select jsonb_agg(t) from (
        select id, invoice_no, customer_name, total_amount, payment_method, status, created_at
          from s order by created_at desc limit 6) t), '[]')
  ) into v_result;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Supplier balances & reports
-- ---------------------------------------------------------------------------
create or replace function public.supplier_summary(p_pharmacy_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'supplier_id', s.id, 'name', s.name,
             'purchases', (select count(*) from public.purchases p where p.supplier_id = s.id),
             'purchased_total', coalesce((select sum(total_amount) from public.purchases p where p.supplier_id = s.id), 0),
             'outstanding', coalesce((select sum(total_amount - amount_paid) from public.purchases p
                                       where p.supplier_id = s.id and p.payment_status <> 'paid'), 0),
             'overdue', coalesce((select sum(total_amount - amount_paid) from public.purchases p
                                   where p.supplier_id = s.id and p.payment_status <> 'paid' and p.due_date < current_date), 0),
             'last_purchase_on', (select max(invoice_date) from public.purchases p where p.supplier_id = s.id))
           order by s.name)
      from public.suppliers s where s.pharmacy_id = p_pharmacy_id), '[]'::jsonb);
end;
$$;

create or replace function public.sales_report(p_pharmacy_id uuid, p_from date, p_to date, p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager}');
  if p_to < p_from or p_to - p_from > 366 then
    raise exception 'Choose a date range of up to one year' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'daily', coalesce((select jsonb_agg(t order by t.day) from (
        select (s.created_at at time zone 'Asia/Kolkata')::date as day, count(*) as bills,
               sum(s.taxable_amount) as taxable, sum(s.tax_amount) as tax, sum(s.discount_amount) as discount,
               sum(s.total_amount) as gross, sum(s.refunded_amount) as refunds,
               sum(s.total_amount - s.refunded_amount) as net
          from public.sales s
         where s.pharmacy_id = p_pharmacy_id and s.status <> 'cancelled'
           and (p_branch_id is null or s.branch_id = p_branch_id)
           and (s.created_at at time zone 'Asia/Kolkata')::date between p_from and p_to
         group by 1) t), '[]'),
    'gst', coalesce((select jsonb_agg(t order by t.gst_rate) from (
        select i.gst_rate, sum(i.taxable_amount) as taxable, sum(i.tax_amount) as tax,
               sum(i.tax_amount) / 2 as cgst, sum(i.tax_amount) / 2 as sgst
          from public.sale_items i join public.sales s on s.id = i.sale_id
         where s.pharmacy_id = p_pharmacy_id and s.status <> 'cancelled'
           and (p_branch_id is null or s.branch_id = p_branch_id)
           and (s.created_at at time zone 'Asia/Kolkata')::date between p_from and p_to
         group by i.gst_rate) t), '[]'));
end;
$$;

-- ---------------------------------------------------------------------------
-- Deterministic analytics for the assistant (no customer data involved)
-- ---------------------------------------------------------------------------

-- Reorder suggestion = avg daily demand × (lead time + cover days) − sellable stock
create or replace function public.reorder_suggestions(
  p_pharmacy_id uuid, p_branch_id uuid default null, p_lookback_days int default 60,
  p_cover_days int default 30, p_lead_time_days int default 5
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lookback int := least(greatest(coalesce(p_lookback_days, 60), 14), 365);
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  return coalesce((
    select jsonb_agg(t order by t.suggested_qty desc) from (
      select p.id as product_id, p.name, p.min_stock_level,
             (select name from public.suppliers where id = p.default_supplier_id) as supplier_name,
             coalesce(st.qty, 0) as sellable_qty,
             round(coalesce(u.units, 0)::numeric / v_lookback, 2) as avg_daily_units,
             greatest(
               ceil(coalesce(u.units, 0)::numeric / v_lookback * (p_cover_days + p_lead_time_days)) - coalesce(st.qty, 0),
               case when coalesce(st.qty, 0) <= p.min_stock_level then p.min_stock_level * 2 - coalesce(st.qty, 0) else 0 end
             )::int as suggested_qty,
             case when coalesce(u.units, 0) = 0 then null
                  else round(coalesce(st.qty, 0) / (u.units::numeric / v_lookback), 0) end as days_of_cover
        from public.products p
        left join private.units_sold(p_pharmacy_id, p_branch_id, now() - make_interval(days => v_lookback)) u
          on u.product_id = p.id
        left join lateral (
          select sum(b.quantity) as qty from public.medicine_batches b
           where b.product_id = p.id and b.expiry_date >= current_date
             and (p_branch_id is null or b.branch_id = p_branch_id)) st on true
       where p.pharmacy_id = p_pharmacy_id and not p.is_archived
    ) t where t.suggested_qty > 0
    limit 100), '[]'::jsonb);
end;
$$;

-- Expiry risk = units expected to remain unsold at expiry given recent demand.
create or replace function public.expiry_risk(p_pharmacy_id uuid, p_branch_id uuid default null, p_horizon_days int default 180)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_role(p_pharmacy_id, '{owner,manager,pharmacist}');
  return coalesce((
    select jsonb_agg(t order by t.value_at_risk desc) from (
      select b.id as batch_id, p.name, b.batch_no, b.expiry_date, b.quantity,
             (b.expiry_date - current_date) as days_left,
             round(coalesce(u.units, 0)::numeric / 60, 2) as avg_daily_units,
             greatest(b.quantity - floor(coalesce(u.units, 0)::numeric / 60 * (b.expiry_date - current_date)), 0)::int as units_at_risk,
             round(greatest(b.quantity - floor(coalesce(u.units, 0)::numeric / 60 * (b.expiry_date - current_date)), 0)
                   * b.purchase_price, 2) as value_at_risk
        from public.medicine_batches b
        join public.products p on p.id = b.product_id
        left join private.units_sold(p_pharmacy_id, p_branch_id, now() - interval '60 days') u on u.product_id = p.id
       where b.pharmacy_id = p_pharmacy_id and b.quantity > 0
         and b.expiry_date between current_date and current_date + least(coalesce(p_horizon_days, 180), 730)
         and (p_branch_id is null or b.branch_id = p_branch_id)
    ) t where t.units_at_risk > 0
    limit 100), '[]'::jsonb);
end;
$$;

revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated, service_role;
revoke execute on function private.units_sold(uuid, uuid, timestamptz) from public;

-- ===== FILE: supabase/migrations/20261114000007_platform_demo.sql =====
-- ============================================================================
-- PharmaTrack Pro — 007 Platform administration, storage, demo tenant
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Platform super-admin RPCs (profiles.is_platform_admin = true)
-- ---------------------------------------------------------------------------
create or replace function private.require_platform_admin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_platform_admin() then
    raise exception 'Platform administrator access required' using errcode = '42501';
  end if;
end;
$$;

create or replace function public.platform_overview()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_platform_admin();
  return jsonb_build_object(
    'pharmacies', jsonb_build_object(
      'total', (select count(*) from public.pharmacies where not is_demo),
      'active', (select count(*) from public.pharmacies where status = 'active' and not is_demo),
      'trial', (select count(*) from public.pharmacies where status = 'trial' and not is_demo),
      'suspended', (select count(*) from public.pharmacies where status = 'suspended' and not is_demo),
      'new_30d', (select count(*) from public.pharmacies where created_at >= now() - interval '30 days' and not is_demo)),
    'plans', coalesce((select jsonb_object_agg(plan, n) from (
        select plan, count(*) as n from public.pharmacies where not is_demo group by plan) t), '{}'),
    'users', (select count(*) from public.profiles),
    'sales_30d', jsonb_build_object(
      'bills', (select count(*) from public.sales s join public.pharmacies p on p.id = s.pharmacy_id
                 where not p.is_demo and s.status <> 'cancelled' and s.created_at >= now() - interval '30 days'),
      'gmv', coalesce((select sum(s.total_amount - s.refunded_amount) from public.sales s
                        join public.pharmacies p on p.id = s.pharmacy_id
                       where not p.is_demo and s.status <> 'cancelled' and s.created_at >= now() - interval '30 days'), 0)),
    'ai_requests_30d', (select count(*) from public.ai_requests where created_at >= now() - interval '30 days'),
    'tenants', coalesce((select jsonb_agg(t order by t.created_at desc) from (
        select p.id, p.name, p.city, p.status, p.plan, p.plan_renews_at, p.is_demo, p.created_at,
               (select count(*) from public.pharmacy_members m where m.pharmacy_id = p.id and m.is_active) as members,
               (select count(*) from public.branches b where b.pharmacy_id = p.id) as branches,
               (select count(*) from public.products pr where pr.pharmacy_id = p.id and not pr.is_archived) as products,
               (select max(created_at) from public.sales s where s.pharmacy_id = p.id) as last_sale_at,
               (select pr.email from public.pharmacy_members m join public.profiles pr on pr.id = m.user_id
                 where m.pharmacy_id = p.id and m.role = 'owner' order by m.created_at limit 1) as owner_email
          from public.pharmacies p) t), '[]'),
    'recent_activity', coalesce((select jsonb_agg(t) from (
        select a.created_at, a.action, a.entity, p.name as pharmacy
          from public.audit_logs a left join public.pharmacies p on p.id = a.pharmacy_id
         where a.action in ('pharmacy.create', 'platform.status', 'platform.plan', 'member.invite')
         order by a.created_at desc limit 25) t), '[]'));
end;
$$;

create or replace function public.platform_update_pharmacy(
  p_pharmacy_id uuid, p_status public.pharmacy_status default null,
  p_plan public.subscription_plan default null, p_plan_renews_at date default null, p_reason text default null
) returns public.pharmacies language plpgsql security definer set search_path = '' as $$
declare v_row public.pharmacies;
begin
  perform private.require_platform_admin();
  update public.pharmacies
     set status = coalesce(p_status, status), plan = coalesce(p_plan, plan),
         plan_renews_at = coalesce(p_plan_renews_at, plan_renews_at)
   where id = p_pharmacy_id returning * into v_row;
  if not found then raise exception 'Pharmacy not found' using errcode = 'P0002'; end if;
  perform private.audit(p_pharmacy_id, case when p_status is not null then 'platform.status' else 'platform.plan' end,
    'pharmacies', p_pharmacy_id::text,
    jsonb_build_object('status', p_status, 'plan', p_plan, 'reason', p_reason));
  return v_row;
end;
$$;

-- ---------------------------------------------------------------------------
-- Storage (only on a real Supabase project; skipped where storage is absent)
--   pharmacy-assets/{pharmacy_id}/logo.png        — logos on invoices
--   purchase-invoices/{pharmacy_id}/{file}        — scanned supplier invoices
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('pharmacy-assets', 'pharmacy-assets', false, 2097152, array['image/png', 'image/jpeg', 'image/webp']),
           ('purchase-invoices', 'purchase-invoices', false, 10485760, array['image/png', 'image/jpeg', 'image/webp', 'application/pdf'])
    on conflict (id) do nothing;

    execute $p$
      create policy "tenant files readable by members" on storage.objects for select to authenticated
      using (bucket_id in ('pharmacy-assets', 'purchase-invoices')
             and private.is_member(((storage.foldername(name))[1])::uuid))$p$;
    execute $p$
      create policy "invoice uploads by inventory staff" on storage.objects for insert to authenticated
      with check (bucket_id = 'purchase-invoices'
                  and private.has_role(((storage.foldername(name))[1])::uuid, '{owner,manager,pharmacist}'))$p$;
    execute $p$
      create policy "logo uploads by owner" on storage.objects for insert to authenticated
      with check (bucket_id = 'pharmacy-assets'
                  and private.has_role(((storage.foldername(name))[1])::uuid, '{owner}'))$p$;
    execute $p$
      create policy "logo updates by owner" on storage.objects for update to authenticated
      using (bucket_id = 'pharmacy-assets'
             and private.has_role(((storage.foldername(name))[1])::uuid, '{owner}'))$p$;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Realtime: stream new sales, stock changes and notifications to open tabs.
-- RLS still applies to realtime subscribers.
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notifications, public.sales, public.medicine_batches;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Demo tenant
--
-- public.seed_demo_pharmacy() rebuilds one clearly marked demo pharmacy
-- (fixed id, is_demo = true, "[DEMO]" in its name) from scratch. Running it
-- again deletes and recreates only that tenant, so it never duplicates rows
-- and never touches real pharmacies. Only service_role may call it.
-- Stock enters through receive_purchase and leaves through create_sale, so the
-- demo ledger, dashboard and alerts are produced by the same code paths a real
-- pharmacy uses.
-- ---------------------------------------------------------------------------
create or replace function private.ean13(p_body text)
returns text language plpgsql immutable set search_path = '' as $$
declare v_sum int := 0; i int;
begin
  for i in 1..12 loop
    v_sum := v_sum + substr(p_body, i, 1)::int * case when i % 2 = 0 then 3 else 1 end;
  end loop;
  return p_body || ((10 - v_sum % 10) % 10)::text;
end;
$$;

create or replace function private.act_as(p_user uuid)
returns void language sql set search_path = '' as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user::text, true);
$$;

create or replace function public.seed_demo_pharmacy(p_owner uuid, p_pharmacist uuid default null, p_cashier uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c_pharmacy constant uuid := 'd0000000-0000-4000-8000-000000000001';
  c_main     constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  c_branch2  constant uuid := 'd0000000-0000-4000-8000-0000000000b2';
  v_sup uuid[]; v_products uuid[]; v_pid uuid; v_purchase jsonb; v_items jsonb;
  v_sale jsonb; v_sale_ids uuid[] := '{}'; v_i int; v_j int; v_lines int; v_day int;
  v_product record; v_ok int := 0; v_failed int := 0; v_methods text[] := array['cash','cash','upi','upi','card','credit'];
  v_customers text[][] := array[['Anita Verma','9810000001'],['Rohit Mehra','9810000002'],['Sunita Rao','9810000003'],
                                ['Imran Khan','9810000004'],['Kavya Nair','9810000005']];
begin
  if p_owner is null or not exists (select 1 from public.profiles where id = p_owner) then
    raise exception 'Demo owner profile not found' using errcode = 'P0002';
  end if;
  perform setseed(0.4242);

  -- 1. Remove the previous demo tenant (children first; ledger tables use NO ACTION FKs).
  delete from public.stock_movements where pharmacy_id = c_pharmacy;
  delete from public.sale_return_items where pharmacy_id = c_pharmacy;
  delete from public.sale_returns where pharmacy_id = c_pharmacy;
  delete from public.sale_items where pharmacy_id = c_pharmacy;
  delete from public.sales where pharmacy_id = c_pharmacy;
  delete from public.supplier_payments where pharmacy_id = c_pharmacy;
  delete from public.purchase_items where pharmacy_id = c_pharmacy;
  delete from public.purchases where pharmacy_id = c_pharmacy;
  delete from public.medicine_batches where pharmacy_id = c_pharmacy;
  delete from public.pharmacies where id = c_pharmacy;

  -- 2. Tenant, branches, staff
  insert into public.pharmacies (id, name, legal_name, gstin, drug_license_no, phone, email, address, city, state,
                                 pincode, status, plan, is_demo, created_by)
  values (c_pharmacy, '[DEMO] Sanjeevani Pharmacy', 'Sanjeevani Healthcare (Demo)', '07AAACS1234D1Z5',
          'DL-DEMO-20B-0001', '011-40000000', 'demo@pharmatrack.example', '14 Market Road, Lajpat Nagar',
          'New Delhi', 'Delhi', '110024', 'active', 'pro', true, p_owner);
  insert into public.branches (id, pharmacy_id, name, address, is_default) values
    (c_main, c_pharmacy, 'Lajpat Nagar (Main)', '14 Market Road, Lajpat Nagar', true),
    (c_branch2, c_pharmacy, 'Saket', 'Shop 3, PVR Complex, Saket', false);
  insert into public.pharmacy_members (pharmacy_id, user_id, role, invited_by) values (c_pharmacy, p_owner, 'owner', p_owner);
  if p_pharmacist is not null then
    insert into public.pharmacy_members (pharmacy_id, user_id, role, invited_by) values (c_pharmacy, p_pharmacist, 'pharmacist', p_owner);
  end if;
  if p_cashier is not null then
    insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
    values (c_pharmacy, p_cashier, 'cashier', c_main, p_owner);
  end if;

  -- 3. Suppliers
  with ins as (
    insert into public.suppliers (pharmacy_id, name, contact_person, phone, email, gstin, payment_terms_days, is_demo)
    values (c_pharmacy, 'Delhi Medico Distributors', 'Vikas Gupta', '9811100001', 'orders@delhimedico.example', '07AABCD1111E1Z1', 30, true),
           (c_pharmacy, 'Apollo Pharma Wholesale', 'Neha Arora', '9811100002', 'sales@apollowholesale.example', '07AABCA2222F1Z2', 21, true),
           (c_pharmacy, 'Shree Ganesh Agencies', 'Mahesh Jain', '9811100003', null, '07AABCS3333G1Z3', 15, true),
           (c_pharmacy, 'MedLife Surgicals', 'Arjun Singh', '9811100004', 'arjun@medlifesurg.example', null, 45, true)
    returning id, name)
  select array_agg(id order by name) into v_sup from ins;

  -- 4. Catalogue (barcodes use the GS1 in-store range 2xxxxxxxxxxx so they cannot clash with real products)
  with ins as (
    insert into public.products (pharmacy_id, name, generic_name, composition, manufacturer, barcode, category, schedule,
                                 hsn_code, gst_rate, unit, pack_size, min_stock_level, rack_location, is_demo, created_by)
    select c_pharmacy, d.name, d.generic, d.comp, d.mfr, private.ean13('2000000' || lpad(d.n::text, 5, '0')),
           d.cat, d.sch, d.hsn, d.gst, d.unit, d.pack, d.minq, d.rack, true, p_owner
      from (values
        (1,  'Dolo 650 Tablet', 'Paracetamol', 'Paracetamol 650 mg', 'Micro Labs', 'Tablet', 'OTC', '3004', 12, 'strip', 15, 40, 'A1'),
        (2,  'Crocin Advance Tablet', 'Paracetamol', 'Paracetamol 500 mg', 'GSK', 'Tablet', 'OTC', '3004', 12, 'strip', 15, 30, 'A1'),
        (3,  'Azithral 500 Tablet', 'Azithromycin', 'Azithromycin 500 mg', 'Alembic', 'Tablet', 'H', '3004', 12, 'strip', 3, 15, 'B2'),
        (4,  'Augmentin 625 Duo Tablet', 'Amoxicillin + Clavulanic Acid', 'Amoxicillin 500 mg + Clavulanic acid 125 mg', 'GSK', 'Tablet', 'H', '3004', 12, 'strip', 10, 15, 'B2'),
        (5,  'Pan 40 Tablet', 'Pantoprazole', 'Pantoprazole 40 mg', 'Alkem', 'Tablet', 'H', '3004', 12, 'strip', 15, 30, 'A3'),
        (6,  'Omez 20 Capsule', 'Omeprazole', 'Omeprazole 20 mg', 'Dr. Reddy''s', 'Capsule', 'H', '3004', 12, 'strip', 20, 20, 'A3'),
        (7,  'Glycomet GP 1 Tablet', 'Glimepiride + Metformin', 'Glimepiride 1 mg + Metformin 500 mg', 'USV', 'Tablet', 'H', '3004', 12, 'strip', 15, 25, 'C1'),
        (8,  'Telma 40 Tablet', 'Telmisartan', 'Telmisartan 40 mg', 'Glenmark', 'Tablet', 'H', '3004', 12, 'strip', 15, 25, 'C1'),
        (9,  'Amlong 5 Tablet', 'Amlodipine', 'Amlodipine 5 mg', 'Micro Labs', 'Tablet', 'H', '3004', 12, 'strip', 15, 20, 'C2'),
        (10, 'Atorva 10 Tablet', 'Atorvastatin', 'Atorvastatin 10 mg', 'Zydus', 'Tablet', 'H', '3004', 12, 'strip', 15, 20, 'C2'),
        (11, 'Thyronorm 50 Tablet', 'Levothyroxine', 'Levothyroxine 50 mcg', 'Abbott', 'Tablet', 'H', '3004', 12, 'bottle', 100, 10, 'C3'),
        (12, 'Montair LC Tablet', 'Montelukast + Levocetirizine', 'Montelukast 10 mg + Levocetirizine 5 mg', 'Cipla', 'Tablet', 'H', '3004', 12, 'strip', 10, 15, 'B1'),
        (13, 'Allegra 120 Tablet', 'Fexofenadine', 'Fexofenadine 120 mg', 'Sanofi', 'Tablet', 'H', '3004', 12, 'strip', 10, 15, 'B1'),
        (14, 'Benadryl Cough Syrup 100 ml', 'Diphenhydramine', 'Diphenhydramine + Ammonium chloride', 'J&J', 'Syrup', 'OTC', '3004', 12, 'bottle', 1, 10, 'D1'),
        (15, 'Ascoril LS Syrup 100 ml', 'Ambroxol + Levosalbutamol', 'Ambroxol + Levosalbutamol + Guaifenesin', 'Glenmark', 'Syrup', 'H', '3004', 12, 'bottle', 1, 10, 'D1'),
        (16, 'Calpol 250 Suspension 60 ml', 'Paracetamol', 'Paracetamol 250 mg/5 ml', 'GSK', 'Suspension', 'OTC', '3004', 12, 'bottle', 1, 8, 'D2'),
        (17, 'Shelcal 500 Tablet', 'Calcium + Vitamin D3', 'Calcium carbonate 1250 mg + Vitamin D3 250 IU', 'Torrent', 'Supplement', 'OTC', '3004', 12, 'strip', 15, 15, 'E1'),
        (18, 'Becosules Capsule', 'Vitamin B-complex', 'B-complex with Vitamin C', 'Pfizer', 'Capsule', 'OTC', '3004', 12, 'strip', 20, 15, 'E1'),
        (19, 'Electral Powder 21 g', 'ORS', 'Oral rehydration salts (WHO)', 'FDC', 'Powder', 'OTC', '3004', 12, 'sachet', 1, 30, 'E2'),
        (20, 'Volini Gel 30 g', 'Diclofenac', 'Diclofenac diethylamine 1.16% w/w', 'Sun Pharma', 'Gel', 'OTC', '3004', 12, 'tube', 1, 8, 'F1'),
        (21, 'Betadine Ointment 20 g', 'Povidone-iodine', 'Povidone-iodine 5% w/w', 'Win-Medicare', 'Ointment', 'OTC', '3004', 12, 'tube', 1, 6, 'F1'),
        (22, 'Candid Cream 15 g', 'Clotrimazole', 'Clotrimazole 1% w/w', 'Glenmark', 'Cream', 'OTC', '3004', 12, 'tube', 1, 6, 'F2'),
        (23, 'Otrivin Nasal Drops 10 ml', 'Xylometazoline', 'Xylometazoline 0.1% w/v', 'GSK', 'Drops', 'OTC', '3004', 12, 'bottle', 1, 6, 'F2'),
        (24, 'Asthalin Inhaler 200 MD', 'Salbutamol', 'Salbutamol 100 mcg/dose', 'Cipla', 'Inhaler', 'H', '3004', 12, 'unit', 1, 5, 'B3'),
        (25, 'Huminsulin R 40 IU Vial', 'Human insulin', 'Regular human insulin 40 IU/ml', 'Lilly', 'Injection', 'H', '3004', 5, 'vial', 1, 4, 'Fridge'),
        (26, 'Accu-Chek Active Strips (50)', null, 'Blood glucose test strips', 'Roche', 'Device', 'OTC', '9027', 12, 'box', 1, 5, 'G1'),
        (27, 'Omron Digital Thermometer', null, 'Digital thermometer MC-246', 'Omron', 'Device', 'OTC', '9025', 18, 'unit', 1, 3, 'G1'),
        (28, 'Surgical Mask 3-Ply (Box of 50)', null, '3-ply non-woven mask', 'MedLife', 'Surgical', 'OTC', '6307', 5, 'box', 1, 5, 'G2'),
        (29, 'Limcee 500 Chewable Tablet', 'Vitamin C', 'Ascorbic acid 500 mg', 'Abbott', 'Supplement', 'OTC', '2936', 18, 'strip', 15, 15, 'E1'),
        (30, 'Cetaphil Gentle Cleanser 125 ml', null, 'Gentle skin cleanser', 'Galderma', 'Personal Care', 'OTC', '3401', 18, 'bottle', 1, 3, 'H1')
      ) as d(n, name, generic, comp, mfr, cat, sch, hsn, gst, unit, pack, minq, rack)
    returning id, barcode)
  select array_agg(id order by barcode) into v_products from ins;

  -- 5. Purchases as the owner, 70 and 25 days ago, through the real RPC.
  perform private.act_as(p_owner);
  for v_i in 1..2 loop
    select jsonb_agg(jsonb_build_object(
             'product_id', p.id,
             'batch_no', upper(substr(md5(p.id::text || v_i), 1, 2)) || (2600 + v_i * 10 + n)::text,
             'mfg_date', (current_date - 200)::text,
             -- a spread of expiries: some within 15/45/80 days, most 8–24 months out
             'expiry_date', (current_date + case when n % 11 = 0 then 15 when n % 7 = 0 then 45
                                                 when n % 5 = 0 then 80 else 240 + n * 17 end)::text,
             'quantity', case when n in (8, 13, 24) and v_i = 2 then 6 else 30 + (n * 7) % 60 end,
             'free_quantity', case when n % 4 = 0 then 5 else 0 end,
             'purchase_price', round(12 + (n * 13.7)::numeric % 180, 2),
             'selling_price', round((12 + (n * 13.7)::numeric % 180) * 1.25, 2),
             'mrp', round((12 + (n * 13.7)::numeric % 180) * 1.35, 2)))
      into v_items
      from (select id, row_number() over (order by barcode)::int as n from public.products where pharmacy_id = c_pharmacy) p
     where (v_i = 1 and p.n <= 22) or (v_i = 2 and p.n > 8);

    v_purchase := public.receive_purchase(c_pharmacy, c_main, v_sup[v_i], 'DEMO-INV-' || (4100 + v_i), current_date - (75 - (v_i - 1) * 45),
                                          v_items, case when v_i = 1 then null else 0 end, 'upi', null, 'Demo purchase', null);
    if v_i = 1 then
      perform public.record_supplier_payment((v_purchase->>'id')::uuid, (v_purchase->>'total_amount')::numeric, 'upi', 'DEMO-UTR-1');
    end if;
    update public.purchases set is_demo = true, created_at = (current_date - (75 - (v_i - 1) * 45))::timestamptz
     where id = (v_purchase->>'id')::uuid;
  end loop;
  update public.stock_movements m set created_at = p.created_at
    from public.purchases p where m.reference_id = p.id and m.pharmacy_id = c_pharmacy;

  -- Smaller stock at the second branch
  select jsonb_agg(jsonb_build_object('product_id', p.id, 'batch_no', 'SK' || (100 + p.n),
           'expiry_date', (current_date + 300)::text, 'quantity', 12, 'purchase_price', 20 + p.n,
           'selling_price', 26 + p.n, 'mrp', 30 + p.n))
    into v_items
    from (select id, row_number() over (order by barcode)::int as n from public.products where pharmacy_id = c_pharmacy) p
   where p.n <= 10;
  v_purchase := public.receive_purchase(c_pharmacy, c_branch2, v_sup[3], 'DEMO-INV-4200', current_date - 20, v_items,
                                        0, 'cash', null, 'Demo purchase (Saket)', null);
  update public.purchases set is_demo = true where id = (v_purchase->>'id')::uuid;

  -- One already-expired batch to demonstrate write-offs (cannot be received through purchases).
  insert into public.medicine_batches (pharmacy_id, branch_id, product_id, supplier_id, batch_no, mfg_date, expiry_date,
                                       purchase_price, selling_price, mrp, quantity, is_demo)
  select c_pharmacy, c_main, v_products[16], v_sup[1], 'EXP2401', current_date - 700, current_date - 12, 28, 35, 38, 7, true;
  insert into public.stock_movements (pharmacy_id, branch_id, product_id, batch_id, movement_type, quantity_change,
                                      balance_after, unit_cost, reference_type, reason, created_by, created_at)
  select pharmacy_id, branch_id, product_id, id, 'opening', 7, 7, 28, 'seed', 'Demo opening stock', p_owner, current_date - 400
    from public.medicine_batches where pharmacy_id = c_pharmacy and batch_no = 'EXP2401';

  -- 6. ~60 days of sales through create_sale, then back-dated.
  for v_day in reverse 59..0 loop
    for v_i in 1..(2 + floor(random() * 5))::int loop
      v_lines := 1 + floor(random() * 3)::int;
      -- Hash-based choices (not random()) so re-seeding yields identical data
      -- regardless of physical row order.
      select jsonb_agg(jsonb_build_object('product_id', x.product_id, 'quantity', 1 + (x.h % 2),
                                          'discount_pct', case when x.h % 7 = 0 then 5 else 0 end))
        into v_items
        from (select b.product_id, abs(hashtext(x2.pos || ':' || v_day || ':' || v_i)) as h
                from public.medicine_batches b
                cross join lateral (select array_position(v_products, b.product_id) as pos) x2
               where b.branch_id = c_main and b.quantity > 4 and b.expiry_date >= current_date
                 -- products 26–30 never sell, so slow-moving / dead-stock alerts have data
                 and x2.pos < 26
               group by b.product_id, x2.pos
               -- skew demand so some products are clearly fast or slow movers
               order by (abs(hashtext(x2.pos || ':' || v_day || ':' || v_i)) % 1000) * (1 + x2.pos % 6), x2.pos
               limit v_lines) x;
      continue when v_items is null;
      begin
        v_sale := public.create_sale(c_pharmacy, c_main, v_items, v_methods[1 + floor(random() * 6)::int]::public.payment_method,
                                     gen_random_uuid(),
                                     case when random() < 0.3 then v_customers[1 + floor(random() * 5)::int][1] end,
                                     case when random() < 0.3 then v_customers[1 + floor(random() * 5)::int][2] end);
        v_sale_ids := v_sale_ids || (v_sale->>'id')::uuid;
        update public.sales
           set created_at = date_trunc('day', now()) - make_interval(days => v_day)
                            + make_interval(hours => 9 + floor(random() * 12)::int, mins => floor(random() * 60)::int),
               created_by = case when p_cashier is not null and random() < 0.5 then p_cashier else p_owner end,
               is_demo = true
         where id = (v_sale->>'id')::uuid;
        update public.stock_movements m set created_at = s.created_at
          from public.sales s where s.id = (v_sale->>'id')::uuid and m.reference_id = s.id;
        v_ok := v_ok + 1;
      exception when others then
        v_failed := v_failed + 1;
      end;
    end loop;
  end loop;

  -- A return and a cancellation so those screens have history.
  if array_length(v_sale_ids, 1) > 10 then
    perform public.process_return(v_sale_ids[5],
      (select jsonb_agg(jsonb_build_object('sale_item_id', id, 'quantity', 1, 'restock', true))
         from (select id from public.sale_items where sale_id = v_sale_ids[5] limit 1) t),
      'customer_request', 'cash', 'Demo return');
    perform public.cancel_sale(v_sale_ids[array_length(v_sale_ids, 1) - 3], 'Billing error (demo)');
  end if;

  perform public.refresh_alert_notifications(c_pharmacy);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);

  return jsonb_build_object('pharmacy_id', c_pharmacy, 'products', array_length(v_products, 1),
                            'sales', v_ok, 'skipped_sales', v_failed);
end;
$$;

revoke execute on function public.seed_demo_pharmacy(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.seed_demo_pharmacy(uuid, uuid, uuid) to service_role;
revoke execute on function public.platform_overview() from public, anon;
revoke execute on function public.platform_update_pharmacy(uuid, public.pharmacy_status, public.subscription_plan, date, text) from public, anon;
grant execute on function public.platform_overview() to authenticated;
grant execute on function public.platform_update_pharmacy(uuid, public.pharmacy_status, public.subscription_plan, date, text) to authenticated;

-- ===== FILE: supabase/migrations/20261116000008_profile_repair.sql =====
-- ============================================================================
-- PharmaTrack Pro — 008 Profile repair
--
-- Profiles are created by a trigger on auth.users. Accounts that signed up
-- before the migrations were applied (or while the trigger was missing) have
-- no profile, and the app cannot load them. This migration:
--   1. back-fills a profile for every existing auth user that lacks one;
--   2. adds ensure_profile(), which the app calls to self-heal on sign-in.
-- Safe to run more than once.
-- ============================================================================

insert into public.profiles (id, email, full_name, phone)
select u.id, u.email, coalesce(u.raw_user_meta_data->>'full_name', ''), u.raw_user_meta_data->>'phone'
  from auth.users u
 where u.email is not null
   and not exists (select 1 from public.profiles p where p.id = u.id)
on conflict do nothing;

create or replace function public.ensure_profile()
returns public.profiles language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_profile public.profiles;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  insert into public.profiles (id, email, full_name, phone)
  select u.id, u.email, coalesce(u.raw_user_meta_data->>'full_name', ''), u.raw_user_meta_data->>'phone'
    from auth.users u
   where u.id = v_uid and u.email is not null
  on conflict do nothing;

  select * into v_profile from public.profiles where id = v_uid;
  if not found then
    raise exception 'Your account profile could not be created. Contact support.' using errcode = 'P0002';
  end if;
  return v_profile;
end;
$$;

revoke execute on function public.ensure_profile() from public, anon;
grant execute on function public.ensure_profile() to authenticated;

-- ===== FILE: supabase/migrations/20261116000009_staff_invites.sql =====
-- ============================================================================
-- PharmaTrack Pro — 009 Staff invites without the service-role key
--
-- Owners add staff by email:
--   • if that email already has an account, it joins the pharmacy at once;
--   • otherwise a pending invite is stored, and the person joins automatically
--     (with the chosen role and branch) the moment they sign up with that email.
-- Everything runs inside the database under the owner's own session, so no
-- secret key or backend server is required. Safe to run more than once.
-- ============================================================================

create table if not exists public.pharmacy_invites (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  email       text not null check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  full_name   text,
  role        public.member_role not null check (role <> 'owner'),
  branch_id   uuid references public.branches (id) on delete set null,
  invited_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),
  accepted_at timestamptz
);
create unique index if not exists pharmacy_invites_open
  on public.pharmacy_invites (pharmacy_id, lower(email)) where accepted_at is null;
create index if not exists pharmacy_invites_email_open on public.pharmacy_invites (lower(email)) where accepted_at is null;
create index if not exists pharmacy_invites_branch_idx on public.pharmacy_invites (branch_id);
create index if not exists pharmacy_invites_invited_by_idx on public.pharmacy_invites (invited_by);

alter table public.pharmacy_invites enable row level security;
revoke all on public.pharmacy_invites from anon;
revoke insert, update on public.pharmacy_invites from authenticated;

drop policy if exists invites_select on public.pharmacy_invites;
create policy invites_select on public.pharmacy_invites for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}'));
drop policy if exists invites_delete on public.pharmacy_invites;
create policy invites_delete on public.pharmacy_invites for delete to authenticated
  using (private.has_role(pharmacy_id, '{owner}'));

-- ---------------------------------------------------------------------------
-- add_staff_member: owner-only. Returns {status: added | reactivated | invited}.
-- ---------------------------------------------------------------------------
create or replace function public.add_staff_member(
  p_pharmacy_id uuid, p_email text, p_role public.member_role,
  p_full_name text default null, p_branch_id uuid default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(p_email));
  v_profile public.profiles;
  v_member public.pharmacy_members;
begin
  perform private.require_role(p_pharmacy_id, '{owner}');
  if p_role is null or p_role = 'owner' then
    raise exception 'Staff can be added as manager, pharmacist or cashier' using errcode = '22023';
  end if;
  if v_email is null or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Enter a valid email address' using errcode = '22023';
  end if;
  if p_branch_id is not null and not exists (
       select 1 from public.branches where id = p_branch_id and pharmacy_id = p_pharmacy_id and is_active) then
    raise exception 'Branch not found in this pharmacy' using errcode = 'P0002';
  end if;

  select * into v_profile from public.profiles where lower(email) = v_email;

  if found then
    select * into v_member from public.pharmacy_members
     where pharmacy_id = p_pharmacy_id and user_id = v_profile.id;
    if found then
      if v_member.is_active then
        raise exception '% is already a member of this pharmacy', v_email using errcode = '23505';
      end if;
      update public.pharmacy_members set is_active = true, role = p_role, branch_id = p_branch_id
       where id = v_member.id;
      return jsonb_build_object('status', 'reactivated', 'email', v_email);
    end if;
    insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
    values (p_pharmacy_id, v_profile.id, p_role, p_branch_id, (select auth.uid()));
    if coalesce(v_profile.full_name, '') = '' and nullif(trim(p_full_name), '') is not null then
      update public.profiles set full_name = trim(p_full_name) where id = v_profile.id;
    end if;
    perform private.audit(p_pharmacy_id, 'member.invite', 'pharmacy_members', v_profile.id::text,
                          jsonb_build_object('email', v_email, 'role', p_role, 'method', 'existing_account'));
    return jsonb_build_object('status', 'added', 'email', v_email);
  end if;

  insert into public.pharmacy_invites (pharmacy_id, email, full_name, role, branch_id, invited_by)
  values (p_pharmacy_id, v_email, nullif(trim(p_full_name), ''), p_role, p_branch_id, (select auth.uid()))
  on conflict (pharmacy_id, lower(email)) where accepted_at is null
  do update set role = excluded.role, branch_id = excluded.branch_id,
                full_name = coalesce(excluded.full_name, public.pharmacy_invites.full_name),
                invited_by = excluded.invited_by, created_at = now();
  perform private.audit(p_pharmacy_id, 'member.invite', 'pharmacy_invites', v_email,
                        jsonb_build_object('email', v_email, 'role', p_role, 'method', 'pending_signup'));
  return jsonb_build_object('status', 'invited', 'email', v_email);
end;
$$;

revoke execute on function public.add_staff_member(uuid, text, public.member_role, text, uuid) from public, anon;
grant execute on function public.add_staff_member(uuid, text, public.member_role, text, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- When a profile is created (sign-up), accept every open invite for its email.
-- ---------------------------------------------------------------------------
create or replace function private.accept_pending_invites()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
  select i.pharmacy_id, new.id, i.role, i.branch_id, i.invited_by
    from public.pharmacy_invites i
    join public.pharmacies p on p.id = i.pharmacy_id
   where lower(i.email) = lower(new.email) and i.accepted_at is null
  on conflict (pharmacy_id, user_id) do nothing;

  update public.pharmacy_invites set accepted_at = now()
   where lower(email) = lower(new.email) and accepted_at is null;
  return new;
end;
$$;

drop trigger if exists profiles_accept_invites on public.profiles;
create trigger profiles_accept_invites after insert on public.profiles
  for each row execute function private.accept_pending_invites();

-- Accounts that already exist and have an open invite are linked now.
insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
select i.pharmacy_id, pr.id, i.role, i.branch_id, i.invited_by
  from public.pharmacy_invites i
  join public.profiles pr on lower(pr.email) = lower(i.email)
 where i.accepted_at is null
on conflict (pharmacy_id, user_id) do nothing;
update public.pharmacy_invites i set accepted_at = now()
 where accepted_at is null and exists (select 1 from public.profiles pr where lower(pr.email) = lower(i.email));

-- ===== FILE: supabase/migrations/20261224000010_catalogue_import.sql =====
-- ============================================================================
-- PharmaTrack Pro — 010 Catalogue import (CSV onboarding)
--
-- import_catalogue(pharmacy, branch, rows) adds many products — and optionally
-- their opening stock — in ONE transaction:
--   • products are matched by barcode, then by name (case-insensitive); a
--     match is reused, never overwritten;
--   • new products are inserted with the row's details;
--   • when a row carries batch_no + expiry_date + quantity, the stock goes in
--     through public.add_opening_stock(), so the stock ledger, audit log,
--     expiry and price checks are exactly the same as entering it by hand;
--   • any invalid row aborts the whole import with "Row N: <reason>".
-- Role: owner, manager or pharmacist of the pharmacy (and the branch).
-- Safe to run more than once.
-- ============================================================================

create or replace function public.import_catalogue(
  p_pharmacy_id uuid, p_branch_id uuid, p_rows jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb;
  v_i int := 0;
  v_product_id uuid;
  v_name text;
  v_barcode text;
  v_created int := 0;
  v_matched int := 0;
  v_batches int := 0;
  v_units bigint := 0;
  v_qty int;
  v_has_stock boolean;
begin
  perform private.require_role(p_pharmacy_id, array['owner', 'manager', 'pharmacist']::public.member_role[]);
  perform private.require_branch(p_pharmacy_id, p_branch_id);

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'The file has no rows to import' using errcode = '22023';
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    raise exception 'Import at most 2000 rows at a time (this file has %)', jsonb_array_length(p_rows)
      using errcode = '54000';
  end if;

  for v_row in select value from jsonb_array_elements(p_rows) loop
    v_i := v_i + 1;
    begin
      v_name := nullif(trim(v_row ->> 'name'), '');
      v_barcode := nullif(trim(v_row ->> 'barcode'), '');
      if v_name is null then
        raise exception 'product name is missing' using errcode = '22023';
      end if;

      v_product_id := null;
      if v_barcode is not null then
        select id into v_product_id from public.products
         where pharmacy_id = p_pharmacy_id and barcode = v_barcode and not is_archived;
      end if;
      if v_product_id is null then
        select id into v_product_id from public.products
         where pharmacy_id = p_pharmacy_id and lower(name) = lower(v_name) and not is_archived
         order by created_at limit 1;
      end if;

      if v_product_id is null then
        insert into public.products
          (pharmacy_id, name, generic_name, composition, manufacturer, barcode, category, schedule,
           hsn_code, gst_rate, unit, pack_size, min_stock_level, rack_location, created_by)
        values (
          p_pharmacy_id, v_name,
          nullif(trim(v_row ->> 'generic_name'), ''),
          nullif(trim(v_row ->> 'composition'), ''),
          nullif(trim(v_row ->> 'manufacturer'), ''),
          v_barcode,
          coalesce(nullif(trim(v_row ->> 'category'), ''), 'Tablet'),
          coalesce(upper(nullif(trim(v_row ->> 'schedule'), '')), 'OTC'),
          nullif(trim(v_row ->> 'hsn_code'), ''),
          coalesce(nullif(trim(v_row ->> 'gst_rate'), '')::numeric, 12),
          coalesce(nullif(trim(v_row ->> 'unit'), ''), 'strip'),
          coalesce(nullif(trim(v_row ->> 'pack_size'), '')::int, 1),
          coalesce(nullif(trim(v_row ->> 'min_stock_level'), '')::int, 10),
          nullif(trim(v_row ->> 'rack_location'), ''),
          auth.uid())
        returning id into v_product_id;
        v_created := v_created + 1;
      else
        v_matched := v_matched + 1;
      end if;

      v_has_stock := nullif(trim(v_row ->> 'batch_no'), '') is not null
                  or nullif(trim(v_row ->> 'quantity'), '') is not null
                  or nullif(trim(v_row ->> 'expiry_date'), '') is not null;
      if v_has_stock then
        if nullif(trim(v_row ->> 'batch_no'), '') is null or nullif(trim(v_row ->> 'expiry_date'), '') is null
           or nullif(trim(v_row ->> 'quantity'), '') is null then
          raise exception 'opening stock needs batch_no, expiry_date and quantity together' using errcode = '22023';
        end if;
        if nullif(trim(v_row ->> 'mrp'), '') is null then
          raise exception 'opening stock needs an MRP' using errcode = '22023';
        end if;
        v_qty := (v_row ->> 'quantity')::int;
        perform public.add_opening_stock(
          v_product_id, p_branch_id, trim(v_row ->> 'batch_no'), (v_row ->> 'expiry_date')::date, v_qty,
          coalesce(nullif(trim(v_row ->> 'purchase_price'), '')::numeric, 0),
          coalesce(nullif(trim(v_row ->> 'selling_price'), '')::numeric, (v_row ->> 'mrp')::numeric),
          (v_row ->> 'mrp')::numeric,
          nullif(trim(v_row ->> 'mfg_date'), '')::date);
        v_batches := v_batches + 1;
        v_units := v_units + v_qty;
      end if;
    exception when others then
      raise exception 'Row %: %', v_i, case
          when sqlstate = '23514' then 'a value is not allowed (check category, schedule, GST rate, pack size, barcode and prices)'
          when sqlstate in ('22P02', '22007', '22008') then 'a number or date could not be read (dates are YYYY-MM-DD)'
          else sqlerrm end
        using errcode = case when sqlstate in ('22P02', '22007', '22008', '23514') then '22023' else sqlstate end;
    end;
  end loop;

  perform private.audit(p_pharmacy_id, 'catalogue.import', 'products', 'csv',
    jsonb_build_object('rows', v_i, 'created', v_created, 'matched', v_matched, 'batches', v_batches, 'units', v_units));

  return jsonb_build_object('rows', v_i, 'created', v_created, 'matched', v_matched, 'batches', v_batches, 'units', v_units);
end;
$$;

revoke execute on function public.import_catalogue(uuid, uuid, jsonb) from public, anon;
grant execute on function public.import_catalogue(uuid, uuid, jsonb) to authenticated;
