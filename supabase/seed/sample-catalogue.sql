-- ============================================================================
-- PharmaTrack Pro — sample catalogue for an existing pharmacy
--
-- Adds 3 suppliers, 30 common medicines/products and stock (through two
-- supplier invoices) to ONE pharmacy, chosen by name below. Stock is received
-- with public.receive_purchase(), exactly as the app does, so batches, the
-- stock ledger, payables and expiry/low-stock alerts are all consistent.
--
-- • Safe to run more than once: existing suppliers/products/invoices are skipped.
-- • Everything it creates is flagged is_demo = true.
-- • No sales are created — make a few bills in the POS to see the dashboard move.
--
-- How to run: Supabase Dashboard → SQL Editor → New query → paste → Run.
-- ============================================================================

do $$
declare
  c_pharmacy_name constant text := 'Rahul Medical Store';   -- ← change if needed
  v_pharmacy uuid; v_branch uuid; v_owner uuid;
  v_sup1 uuid; v_sup2 uuid; v_sup3 uuid;
  v_items jsonb; v_added int;
begin
  select id into v_pharmacy from public.pharmacies where name ilike c_pharmacy_name order by created_at limit 1;
  if v_pharmacy is null then
    raise exception 'No pharmacy named "%". Check the name in Settings.', c_pharmacy_name;
  end if;
  select id into v_branch from public.branches where pharmacy_id = v_pharmacy and is_active order by is_default desc, created_at limit 1;
  select user_id into v_owner from public.pharmacy_members where pharmacy_id = v_pharmacy and role = 'owner' and is_active order by created_at limit 1;
  if v_branch is null or v_owner is null then
    raise exception 'Pharmacy "%" has no active branch or owner.', c_pharmacy_name;
  end if;

  -- 1. Suppliers ------------------------------------------------------------
  insert into public.suppliers (pharmacy_id, name, contact_person, phone, gstin, payment_terms_days, is_demo) values
    (v_pharmacy, 'City Medico Distributors', 'Vikas Gupta', '9811100001', '07AABCD1111E1Z1', 30, true),
    (v_pharmacy, 'Apollo Pharma Wholesale', 'Neha Arora', '9811100002', '07AABCA2222F1Z2', 21, true),
    (v_pharmacy, 'MedLife Surgicals', 'Arjun Singh', '9811100004', null, 45, true)
  on conflict (pharmacy_id, lower(name)) do nothing;
  select id into v_sup1 from public.suppliers where pharmacy_id = v_pharmacy and name = 'City Medico Distributors';
  select id into v_sup2 from public.suppliers where pharmacy_id = v_pharmacy and name = 'Apollo Pharma Wholesale';
  select id into v_sup3 from public.suppliers where pharmacy_id = v_pharmacy and name = 'MedLife Surgicals';

  -- 2. Products (barcodes use the GS1 in-store range 2xxxxxxxxxxx) ---------------
  insert into public.products (pharmacy_id, name, generic_name, composition, manufacturer, barcode, category, schedule,
                               hsn_code, gst_rate, unit, pack_size, min_stock_level, rack_location, default_supplier_id, is_demo, created_by)
  select v_pharmacy, d.name, d.generic, d.comp, d.mfr, private.ean13('2100000' || lpad(d.n::text, 5, '0')),
         d.cat, d.sch, d.hsn, d.gst, d.unit, d.pack, d.minq, d.rack,
         case when d.cat in ('Device', 'Surgical', 'Personal Care') then v_sup3 when d.n % 2 = 0 then v_sup2 else v_sup1 end,
         true, v_owner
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
   where not exists (select 1 from public.products p where p.pharmacy_id = v_pharmacy and lower(p.name) = lower(d.name));
  get diagnostics v_added = row_count;
  raise notice 'Products added: %', v_added;

  -- 3. Stock through supplier invoices (as the owner, via the real RPC) -------
  perform private.act_as(v_owner);

  -- Invoice 1: most products, long expiry; a few deliberately close to expiry
  if not exists (select 1 from public.purchases where pharmacy_id = v_pharmacy and supplier_id = v_sup1 and supplier_invoice_no = 'SAMPLE-STOCK-001') then
    select jsonb_agg(jsonb_build_object(
             'product_id', p.id,
             'batch_no', 'S' || upper(substr(md5(p.id::text), 1, 3)) || lpad(p.n::text, 2, '0'),
             'mfg_date', (current_date - 120)::text,
             'expiry_date', (current_date + case when p.n in (14, 23) then 20      -- critical expiry
                                                 when p.n in (5, 16, 21) then 60  -- expiring soon
                                                 else 300 + p.n * 15 end)::text,
             'quantity', case when p.n in (3, 13, 24) then 4                          -- low stock
                              else 40 + (p.n * 7) % 50 end,
             'free_quantity', case when p.n % 5 = 0 then 5 else 0 end,
             'purchase_price', round(10 + (p.n * 11.3)::numeric % 160, 2),
             'selling_price', round((10 + (p.n * 11.3)::numeric % 160) * 1.25, 2),
             'mrp', round((10 + (p.n * 11.3)::numeric % 160) * 1.32, 2)))
      into v_items
      from (select id, row_number() over (order by barcode)::int as n
              from public.products where pharmacy_id = v_pharmacy and is_demo and not is_archived) p
     where p.n <= 26 and p.n not in (8, 19);   -- 8 and 19 stay out of stock
    if v_items is not null then
      perform public.receive_purchase(v_pharmacy, v_branch, v_sup1, 'SAMPLE-STOCK-001', current_date - 7,
                                      v_items, 0, 'upi', null, 'Sample stock', null);
      raise notice 'Invoice SAMPLE-STOCK-001 received (% lines)', jsonb_array_length(v_items);
    end if;
  end if;

  -- Invoice 2: devices & personal care, part-paid so payables show up
  if not exists (select 1 from public.purchases where pharmacy_id = v_pharmacy and supplier_id = v_sup3 and supplier_invoice_no = 'SAMPLE-STOCK-002') then
    select jsonb_agg(jsonb_build_object(
             'product_id', p.id, 'batch_no', 'ML' || lpad(p.n::text, 3, '0'),
             'expiry_date', (current_date + 700)::text, 'quantity', 12,
             'purchase_price', 80 + p.n * 3, 'selling_price', 110 + p.n * 3, 'mrp', 125 + p.n * 3))
      into v_items
      from (select id, row_number() over (order by barcode)::int as n
              from public.products where pharmacy_id = v_pharmacy and is_demo and not is_archived) p
     where p.n > 26;
    if v_items is not null then
      perform public.receive_purchase(v_pharmacy, v_branch, v_sup3, 'SAMPLE-STOCK-002', current_date - 3,
                                      v_items, 1000, 'cash', null, 'Sample stock', null);
      raise notice 'Invoice SAMPLE-STOCK-002 received (% lines)', jsonb_array_length(v_items);
    end if;
  end if;

  update public.purchases set is_demo = true where pharmacy_id = v_pharmacy and supplier_invoice_no like 'SAMPLE-STOCK-%';
  update public.medicine_batches b set is_demo = true
    from public.products p where p.id = b.product_id and p.pharmacy_id = v_pharmacy and p.is_demo;

  perform public.refresh_alert_notifications(v_pharmacy);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
end;
$$;

-- Check what was loaded:
select p.name as pharmacy,
       (select count(*) from public.products pr where pr.pharmacy_id = p.id and pr.is_demo) as sample_products,
       (select coalesce(sum(b.quantity), 0) from public.medicine_batches b where b.pharmacy_id = p.id and b.is_demo) as sample_units,
       (select count(*) from public.purchases pu where pu.pharmacy_id = p.id and pu.is_demo) as sample_invoices
  from public.pharmacies p where p.name ilike 'Rahul Medical Store';
