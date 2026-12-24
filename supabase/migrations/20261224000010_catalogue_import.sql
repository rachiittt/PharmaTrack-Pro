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
