# PharmaTrack Pro

PharmaTrack Pro is pharmacy management software for independent medical shops and small chains. It tracks stock **batch by batch**, bills from the earliest-expiring stock first (FEFO), receives supplier invoices, warns about expiry and low stock, and reports sales and GST. Every figure comes from the pharmacy's own records in Supabase.

Each pharmacy is a separate tenant. Postgres Row Level Security and transactional database functions make sure a pharmacy only ever sees its own data, and that stock and money cannot drift.

- [Technical audit](docs/TECHNICAL_AUDIT.md): what was wrong with the previous version
- [System design](docs/SYSTEM_DESIGN.md): architecture, data model, security model, workflows, AI design
- [Implementation summary](docs/IMPLEMENTATION_SUMMARY.md): what was built, what was tested, and what still needs configuration

---

## Features

| Area | What it does |
|---|---|
| **Point of sale** | Scan (camera or USB scanner) or search, adjust quantities and discounts, take cash/UPI/card/credit, print a GST tax invoice. Stock is allocated FEFO across batches and never sold expired. Schedule H/H1/X items require the patient and doctor. Retries are safe (idempotent). |
| **Inventory** | Products with generic name, composition, manufacturer, barcode, category, schedule, HSN, GST, rack, minimum level and usual supplier. Batch-wise stock with mfg/expiry dates, purchase price, selling price and MRP. Search, category and status filters, **CSV import** of the whole catalogue with opening stock (one transaction; aliases like Product/Qty/Expiry and dates like 31/07/2028 or 07/2028 understood), CSV export, archive instead of delete. |
| **Barcode scanning** | Native `BarcodeDetector` or ZXing fallback, EAN/UPC/Code-128/Code-39/ITF/QR/DataMatrix, USB/Bluetooth wedge scanners anywhere in the app, manual entry. Codes are checksum-validated, unknown codes show an error and offer **Register product**. |
| **Purchases** | Receive stock against a supplier invoice: batch, mfg, expiry, quantity, free quantity, rate, MRP, selling price, GST. Creates or tops up batches, records the payable and due date, attaches the invoice copy. Supplier payments and outstanding/overdue tracking. |
| **Returns & cancellations** | Partial or full returns with pro-rata refunds and automatic restocking (not for damaged/expired/adverse-reaction returns). Owners/managers can cancel a bill with a reason, and all stock is restored. |
| **Stock ledger** | Every change (opening, purchase, sale, return, cancel, adjustment, damage, expiry write-off) is an immutable movement with balance and user. |
| **Alerts** | Expired, expiring (critical/warning), low stock, out of stock, slow-moving and dead stock, using thresholds each owner configures. Deduplicated notifications delivered in real time. |
| **Dashboard & reports** | Today's sales, period sales vs previous period, gross profit, stock value at cost/MRP, expiry exposure, payables, trend, top products, payment mix. Daily sales, GST summary (CGST/SGST), supplier-wise purchases, stock valuation, all exportable as CSV. |
| **Staff & roles** | Owner, manager, pharmacist and cashier, optionally pinned to a branch. Invite by email or set a temporary password. Activity (audit) log. |
| **Multi-branch** | Stock, bills and purchases per branch; branch switcher for owners and managers. |
| **Platform admin** | Super-admin view of all pharmacies, plans, status (suspend/reactivate), platform GMV and activity. |
| **Command palette** | ⌘K / Ctrl+K anywhere in the app: jump to any screen your role can open, run quick actions (new bill, receive stock, add product, theme) or find a product by name or barcode. |
| **Landing page** | Signed-out visitors see a product page (features, how FEFO billing works, the security model and role matrix) before signing in or creating a pharmacy. |
| **Assistant (AI)** | Ask questions about stock, expiry, reordering and sales. Reorder suggestions and expiry-risk tables are computed in SQL and work without AI. Optional invoice OCR fills the purchase form as a draft for review. |

## Design

A dense, keyboard-first operations UI in **chemist green on warm paper** — the colour of the pharmacy cross — with a serif for public headlines and full light and dark modes. No gradients or decorative badges: colour is used for the one primary action and for status. All colours are CSS tokens in `frontend/src/index.css`; status colours (danger, warning, caution, success, info) are reserved for meaning. Chart series use a fixed, colour-blind-validated categorical order. Every screen works at 375 px wide without horizontal scrolling.

## Technology

| Layer | Stack |
|---|---|
| Frontend | React 19, Vite 8, Tailwind CSS 4, React Router 6, Recharts, lucide-react, react-hot-toast, `@zxing/library` (lazy-loaded) |
| Data & auth | Supabase: Postgres 15+, Auth, Row Level Security, RPC functions, Realtime, Storage |
| Backend | Node 20+, Express 5, zod, helmet, express-rate-limit, `@anthropic-ai/sdk` |
| AI | Claude (`claude-opus-5-5` by default) via the backend only |
| Tests | Node test runner; PGlite (real Postgres in WebAssembly) for database tests |

```
frontend/            React app (browser talks to Supabase directly under RLS)
  src/lib/           Supabase client, API client, formatting, pricing, barcode, roles, CSV
  src/services/      one module per domain (inventory, sales, purchases, …)
  src/context/       session, pharmacy and branch selection
  src/components/    design system (ui/), layout, scanner, inventory, sales
  src/pages/         screens
backend/             Express API for secret-bearing work only (staff invites, AI)
supabase/migrations/ schema, RLS, workflow RPCs, read models, platform + demo seed
supabase/tests/      end-to-end database tests (PGlite)
docs/                audit, system design, implementation summary
```

---

## Getting started

### 1. Prerequisites
- Node.js 20 or newer
- A Supabase project (free tier works), or the Supabase CLI with Docker for a local stack
- Optional: an Anthropic API key for the assistant and invoice reading

### 2. Install
```bash
npm run install:all
```

### 3. Supabase configuration
1. **Create a project** at supabase.com and note the project URL, the `anon` key and the `service_role` key (Project Settings → API).
2. **Apply the migrations** in `supabase/migrations`, in filename order. With the CLI:
   ```bash
   npx supabase link --project-ref <your-project-ref>
   npx supabase db push
   ```
   Or paste each file, in order, into the SQL editor. The migrations create the tables, RLS policies, functions, the private storage buckets `pharmacy-assets` and `purchase-invoices`, and add `notifications`, `sales` and `medicine_batches` to the `supabase_realtime` publication.
3. **Auth settings** (Authentication → URL configuration): set the Site URL to your frontend (e.g. `http://localhost:5173`) and add `http://localhost:5173/reset-password` to the redirect URLs. Email confirmation can stay on; sign-up will then ask users to confirm their email.
4. The old single-tenant migrations are kept for reference in `supabase/legacy/`. **Do not apply them.**

### 4. Environment variables

`backend/.env` (copy from `backend/.env.example`):

| Variable | Required | Notes |
|---|---|---|
| `SUPABASE_URL` | yes | Project URL |
| `SUPABASE_ANON_KEY` | yes | Public anon key |
| `SUPABASE_SERVICE_ROLE_KEY` | yes | **Server only.** Used for staff invites and usage metering |
| `FRONTEND_URL` | yes | Allowed CORS origin(s), comma-separated |
| `PORT` | no | Default `5001` |
| `ANTHROPIC_API_KEY` | no | Enables the assistant and invoice reading |
| `AI_MODEL` | no | Default `claude-opus-5-5` |
| `AI_DAILY_LIMIT_PER_PHARMACY` | no | Default `200` requests/day |
| `DEMO_PASSWORD` | for demo seed | Password for the three demo logins |

`frontend/.env.local` (copy from `frontend/.env.example`). Everything here is public:

| Variable | Notes |
|---|---|
| `VITE_SUPABASE_URL` | Same project URL |
| `VITE_SUPABASE_ANON_KEY` | Same anon key, **never the service-role key** |
| `VITE_API_URL` | Backend base URL; `/api` in development (Vite proxies to port 5001) |

### 5. Run
```bash
npm run dev            # backend on :5001 and frontend on :5173
```
Open http://localhost:5173, create an account, then create your pharmacy. You become its owner.

### 6. Demo data (optional)
```bash
DEMO_PASSWORD='choose-a-strong-password' npm run seed:demo
```
This creates three logins (`demo.owner@pharmatrack.demo`, `demo.pharmacist@…`, `demo.cashier@…`) and rebuilds one pharmacy named **“[DEMO] Sanjeevani Pharmacy”** with 30 products, 4 suppliers, two branches, purchases, about 60 days of sales, a return, a cancellation, expiring and expired batches, and slow and dead stock.

- All of it is stored in Supabase and flagged `is_demo = true`. The app shows a **Demo data** badge.
- Re-running it deletes and rebuilds **only** the demo pharmacy (fixed id), so it never duplicates rows or touches real pharmacies.
- Stock enters through `receive_purchase` and leaves through `create_sale`, the same code paths as a real shop, so the dashboard and alerts are computed exactly as they would be for a customer.
- Remove it with `delete from pharmacies where is_demo;` (child rows cascade). The app works the same without it.

### 7. Platform administrator
```bash
npm run platform-admin -- you@example.com            # grant
npm run platform-admin -- you@example.com --revoke   # revoke
```
This flag cannot be set from the app; it needs the service-role key.

---

## User roles

| Capability | Owner | Manager | Pharmacist | Cashier |
|---|:-:|:-:|:-:|:-:|
| Billing (POS), own sales history | ✓ | ✓ | ✓ | ✓ |
| All sales, returns | ✓ | ✓ | ✓ | – |
| Cancel a bill | ✓ | ✓ | – | – |
| Inventory edits, stock adjustments, purchases | ✓ | ✓ | ✓ | view only |
| Supplier payments, reports, audit log | ✓ | ✓ | – | – |
| Dashboard, alerts, assistant | ✓ | ✓ | ✓ | – |
| Staff, branches, pharmacy settings & thresholds | ✓ | – | – | – |
| Discount limit | manager limit | manager limit | manager limit | cashier limit |

The **platform super-admin** is a separate flag on the profile. Platform admins can manage pharmacies (status, plan) but cannot read a pharmacy's business data unless they are a member of it.

The UI hides what a role cannot use, but enforcement is in the database: RLS policies and role checks inside every RPC. `supabase/tests` verifies this, including that one pharmacy cannot read or act on another's data.

---

## AI integration

**Free by default.** Get a key at [Google AI Studio](https://aistudio.google.com/apikey) (Google account, **no card**) and add it to `backend/.env`:

```
GEMINI_API_KEY=your-key
```

Restart the backend and the assistant and invoice reading switch on. Groq's free tier also works (`GROQ_API_KEY=…`; no invoice reading unless `AI_VISION_MODEL` is set), as does any OpenAI-compatible endpoint (`AI_API_KEY` + `AI_BASE_URL`). Anthropic Claude (`ANTHROPIC_API_KEY`) is supported but **paid per token**; free keys win when several are set, and `AI_PROVIDER` forces one. `AI_MODEL` overrides the default model (`gemini-flash-latest` for Gemini).

**Never pays by surprise.** `backend/src/services/ai/provider.js` guards every call: if the provider ever answers that payment, billing or credit is needed, AI switches itself **off until someone restarts the server on purpose**, and the app says so. When a free daily allowance runs out, the assistant pauses and retries an hour later; the rest of the app keeps working. Keep the AI account free of any card and it cannot charge you.

- Runs only on the backend. The API key never reaches the browser.
- The assistant calls **read-only tools** that execute the pharmacy's own RPCs with the **signed-in user's** token, so RLS scopes every answer. No tool exposes customer, prescription or staff data.
- Numbers come from deterministic SQL (`reorder_suggestions`, `expiry_risk`, `stock_alerts`, `dashboard_summary`). The model explains them, and the same tables are shown in the UI without AI.
- It never changes stock, prices or bills. Reorder and write-off suggestions need a person to act.
- It declines diagnosis, dosing, interaction and substitution questions.
- **Invoice reading** uploads the file to private storage, extracts it with a strict JSON schema, validates the result, matches it to the catalogue and returns a **draft** with per-line warnings. The user reviews it and saves through the normal purchase validation.
- Per-pharmacy daily quota. Usage metadata (not prompt text) is stored in `ai_requests`.
- On free tiers the provider may use what is sent to improve its service; customer names and phones are stripped first, so only stock and sales figures leave the server.

Planned: natural-language reports over `sales_report`, better demand forecasting than moving averages, and supplier price comparison. See [SYSTEM_DESIGN.md §7](docs/SYSTEM_DESIGN.md#7-ai-architecture).

---

## Testing

```bash
npm test          # database + backend + frontend suites
npm run test:db   # 41 Postgres tests: workflows, FEFO, idempotency, RLS, tenant isolation, demo seed
npm run lint      # backend syntax check + frontend ESLint
npm run build     # production frontend build
```
The database tests apply every migration to an in-process Postgres (PGlite) with a stub of Supabase's `auth` schema and run as the `authenticated` role, so RLS is enforced exactly as in Supabase.

## Deployment

### One command on Fly.io (Singapore region, nearest to India)

Both apps ship with a `Dockerfile` and `fly.toml`: the API (`backend/`, Node 22) and the web app (`frontend/`, the Vite build served by nginx with SPA fallback, long-cached hashed assets and security headers).

```bash
flyctl auth login
```

```bash
npm run deploy
```

`scripts/deploy-fly.sh` creates the apps if needed, imports the API secrets from `backend/.env` into Fly's secret store (values are never printed or baked into an image), builds the web app with the **public** values from `frontend/.env.local`, and points each at the other (`VITE_API_URL` → `https://pharmatrack-pro-api.fly.dev/api`, `FRONTEND_URL` → `https://pharmatrack-pro-web.fly.dev`). Deploy one side with `scripts/deploy-fly.sh api` or `web`; rename with `API_APP=… WEB_APP=…`. Machines stop when idle and start on the next request.

Then, once, in **Supabase → Authentication → URL Configuration** set the Site URL to the web app's URL and add `<web URL>/**` to Redirect URLs, so confirmation and password-reset emails open the live site.

### Database

New project: paste `supabase/setup-all.sql` into **SQL Editor → New query → Run**. Existing project: run only the migrations it does not have yet (newest: `20261224000010_catalogue_import.sql`), or `supabase db push`.

### Other hosts

- **Backend** (Render, Railway or any Node host): `npm start` in `backend/` with the variables from `backend/.env.example`; `FRONTEND_URL` = the deployed frontend origin (comma-separate several). HTTPS required.
- **Frontend** (Vercel, Netlify, Cloudflare Pages): build `npm run build` in `frontend/`, output `dist/`, set `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_API_URL` (e.g. `https://api.example.com/api`), optionally `VITE_COMPANY_NAME` and `VITE_CONTACT_EMAIL` for the Terms/Privacy pages, and add an SPA fallback to `index.html`.
- Camera scanning needs HTTPS (or `localhost`). USB scanners and manual entry work anywhere.

### Before you sell

- Put your registered business name and support email in `VITE_COMPANY_NAME` / `VITE_CONTACT_EMAIL`, and have a lawyer review `frontend/src/pages/Legal.jsx` for your entity and plans.
- Enable Supabase **Point-in-Time Recovery or daily backups** on a paid plan; free projects pause after a week without activity.
- Subscription billing is not built in: plans (`free / starter / pro / enterprise`) and `active / suspended` status are set by a platform admin in the Platform screen.

## Security notes
- Never commit `.env` files. Only `*.env.example` files are tracked.
- The service-role key belongs only on the backend server.
- If a real service-role key was ever used in development, rotate it in Supabase before going live.
