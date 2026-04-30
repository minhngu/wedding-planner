# Wedding planner app — comprehensive build plan

> Stack: Python (FastAPI) · PostgreSQL (Neon serverless) · Next.js · Vercel · Anthropic API  
> Frontend: Claude Design system (React + Tailwind)  
> Last updated: April 2026

---

## Context snapshot

Building a wedding planning app for two partners (shared, real-time). Core pain points being solved:
- Vendor chaos — tracking status, contacts, contracts, communications
- Payment anxiety — knowing what's due when, across all vendors
- Task overwhelm — knowing what to do and when
- Budget clarity — committed vs. remaining, by category
- AI assistance — drafting emails, surfacing next actions, flagging risks

The six modules: Vendor hub · Budget & payments · Timeline & tasks · Guest list · Communications log · Inspiration board.

**Build priority order:** Vendor hub → Payment calendar → Budget → Timeline & tasks → Guest list → Communications → AI layer → Inspiration board

---

## Phase 1 — Project scaffold & database

### 1.1 Repository structure

```
wedding-planner/
├── api/                        # FastAPI (Vercel serverless)
│   ├── index.py                # App entrypoint, mounts all routers
│   ├── routers/
│   │   ├── vendors.py
│   │   ├── payments.py
│   │   ├── budget.py
│   │   ├── tasks.py
│   │   ├── guests.py
│   │   ├── comms.py
│   │   └── ai.py
│   ├── models/
│   │   ├── vendor.py           # Pydantic request/response schemas
│   │   ├── payment.py
│   │   ├── task.py
│   │   ├── guest.py
│   │   └── ai.py
│   ├── db/
│   │   ├── connection.py       # asyncpg connection pool
│   │   └── migrations/
│   │       ├── 001_initial.sql
│   │       ├── 002_tasks.sql
│   │       └── 003_guests.sql
│   └── services/
│       ├── vendor_service.py
│       ├── payment_service.py
│       ├── budget_service.py
│       ├── task_service.py
│       └── ai_service.py
├── src/                        # Next.js frontend
│   ├── app/
│   │   ├── layout.tsx
│   │   ├── page.tsx            # Redirect to /dashboard
│   │   ├── (auth)/
│   │   │   ├── login/
│   │   │   └── invite/[token]/
│   │   └── (app)/
│   │       ├── dashboard/
│   │       ├── vendors/
│   │       ├── payments/
│   │       ├── budget/
│   │       ├── tasks/
│   │       ├── guests/
│   │       └── comms/
│   ├── components/
│   │   ├── ui/                 # Shared primitives (Badge, Button, Avatar)
│   │   ├── vendors/
│   │   ├── payments/
│   │   └── layout/             # Sidebar, topbar
│   └── lib/
│       ├── api.ts              # Typed fetch wrappers
│       └── auth.ts
├── vercel.json
├── requirements.txt
└── package.json
```

### 1.2 vercel.json

```json
{
  "rewrites": [
    { "source": "/api/py/(.*)", "destination": "/api/index" }
  ]
}
```

### 1.3 requirements.txt

```
fastapi==0.111.0
uvicorn==0.29.0
asyncpg==0.29.0
pydantic==2.7.0
python-jose==3.3.0
anthropic==0.26.0
resend==0.7.0
python-multipart==0.0.9
```

---

## Phase 2 — Database schema (PostgreSQL)

**Key design rules:**
- All money stored as integers in cents — never floats
- `wedding_id` on every table — single-tenancy per wedding, enables Row Level Security
- `PAYMENTS` is separate from `VENDORS` — one vendor, many payment rows
- `VENDOR_NEEDED` is data-driven (seeded from template, dismissable)
- `COMMS_LOG` is append-only

### 2.1 Migration 001 — core tables

```sql
-- Enable UUID generation
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Root tenant
CREATE TABLE weddings (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name            TEXT NOT NULL,                    -- e.g. "Mia & Jordan"
  wedding_date    DATE NOT NULL,
  total_budget_cents INT NOT NULL DEFAULT 0,
  timezone        TEXT NOT NULL DEFAULT 'America/New_York',
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Partners (max 2 per wedding for now, role: 'owner' | 'partner')
CREATE TABLE users (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id      UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  email           TEXT NOT NULL UNIQUE,
  name            TEXT NOT NULL,
  role            TEXT NOT NULL DEFAULT 'owner',
  invite_token    TEXT,                             -- for partner invite flow
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Vendor categories enum (used for color-coding and "still needed" seeding)
-- 'venue' | 'photography' | 'videography' | 'catering' | 'florals'
-- 'music_ceremony' | 'music_reception' | 'cake' | 'hair_makeup'
-- 'transportation' | 'officiant' | 'other'

CREATE TABLE vendors (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id          UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  name                TEXT NOT NULL,
  category            TEXT NOT NULL,
  status              TEXT NOT NULL DEFAULT 'searching',
  -- status: 'searching' | 'contacted' | 'negotiating' | 'confirmed' | 'cancelled'
  contact_name        TEXT,
  contact_email       TEXT,
  contact_phone       TEXT,
  website_url         TEXT,
  total_cost_cents    INT,                          -- NULL until negotiated
  contract_url        TEXT,                         -- Vercel Blob URL
  contract_signed     BOOLEAN NOT NULL DEFAULT FALSE,
  notes               TEXT,
  last_contacted_at   TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE payments (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vendor_id       UUID NOT NULL REFERENCES vendors(id) ON DELETE CASCADE,
  wedding_id      UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  label           TEXT NOT NULL,                    -- e.g. "Deposit", "Final balance"
  amount_cents    INT NOT NULL,
  due_date        DATE NOT NULL,
  status          TEXT NOT NULL DEFAULT 'upcoming',
  -- status: 'upcoming' | 'due_soon' | 'overdue' | 'paid'
  paid_at         DATE,
  is_estimated    BOOLEAN NOT NULL DEFAULT FALSE,   -- for unconfirmed final balances
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Checklist of vendor categories still needed (seeded on wedding creation)
CREATE TABLE vendor_needed (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id      UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  category        TEXT NOT NULL,
  dismissed       BOOLEAN NOT NULL DEFAULT FALSE
);

-- Communications log per vendor (append-only)
CREATE TABLE comms_log (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vendor_id       UUID NOT NULL REFERENCES vendors(id) ON DELETE CASCADE,
  direction       TEXT NOT NULL,                    -- 'outbound' | 'inbound'
  summary         TEXT NOT NULL,
  contacted_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indexes
CREATE INDEX idx_vendors_wedding ON vendors(wedding_id);
CREATE INDEX idx_payments_wedding ON payments(wedding_id);
CREATE INDEX idx_payments_due_date ON payments(due_date);
CREATE INDEX idx_payments_vendor ON payments(vendor_id);
CREATE INDEX idx_comms_vendor ON comms_log(vendor_id);
```

### 2.2 Migration 002 — tasks

```sql
CREATE TABLE tasks (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id      UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  title           TEXT NOT NULL,
  notes           TEXT,
  due_date        DATE,
  assigned_to     UUID REFERENCES users(id),       -- NULL = both partners
  category        TEXT,                             -- 'venue' | 'admin' | 'personal' etc
  completed       BOOLEAN NOT NULL DEFAULT FALSE,
  completed_at    TIMESTAMPTZ,
  is_template     BOOLEAN NOT NULL DEFAULT FALSE,   -- seeded from master checklist
  months_before   INT,                              -- for template ordering
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_tasks_wedding ON tasks(wedding_id);
CREATE INDEX idx_tasks_due_date ON tasks(due_date);
```

### 2.3 Migration 003 — guests

```sql
CREATE TABLE guests (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id      UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  name            TEXT NOT NULL,
  email           TEXT,
  phone           TEXT,
  rsvp_status     TEXT NOT NULL DEFAULT 'pending',
  -- 'pending' | 'attending' | 'declined' | 'maybe'
  dietary_notes   TEXT,
  plus_ones       INT NOT NULL DEFAULT 0,
  side            TEXT,                             -- 'partner_a' | 'partner_b' | 'shared'
  table_number    INT,
  notes           TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_guests_wedding ON guests(wedding_id);
```

---

## Phase 3 — FastAPI backend

### 3.1 Database connection (api/db/connection.py)

```python
import asyncpg
import os
from contextlib import asynccontextmanager

_pool = None

async def get_pool():
    global _pool
    if _pool is None:
        _pool = await asyncpg.create_pool(
            dsn=os.environ["DATABASE_URL"],
            min_size=1,
            max_size=5,           # keep low for serverless
            command_timeout=10,
        )
    return _pool

@asynccontextmanager
async def get_conn():
    pool = await get_pool()
    async with pool.acquire() as conn:
        yield conn
```

### 3.2 App entrypoint (api/index.py)

```python
from fastapi import FastAPI, Depends, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from api.routers import vendors, payments, budget, tasks, guests, comms, ai

app = FastAPI()

app.add_middleware(
    CORSMiddleware,
    allow_origins=["https://your-app.vercel.app", "http://localhost:3000"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(vendors.router,  prefix="/api/py/vendors")
app.include_router(payments.router, prefix="/api/py/payments")
app.include_router(budget.router,   prefix="/api/py/budget")
app.include_router(tasks.router,    prefix="/api/py/tasks")
app.include_router(guests.router,   prefix="/api/py/guests")
app.include_router(comms.router,    prefix="/api/py/comms")
app.include_router(ai.router,       prefix="/api/py/ai")
```

### 3.3 Vendor router (api/routers/vendors.py) — key endpoints

```
GET    /api/py/vendors?wedding_id=...        List all vendors + needed categories
POST   /api/py/vendors                       Create vendor
GET    /api/py/vendors/{id}                  Get vendor detail (with payments + comms)
PATCH  /api/py/vendors/{id}                  Update vendor (status, notes, contact, etc.)
DELETE /api/py/vendors/{id}                  Delete vendor
POST   /api/py/vendors/{id}/payments         Add payment to vendor schedule
PATCH  /api/py/vendors/{id}/payments/{pid}   Mark payment paid / edit
POST   /api/py/vendors/{id}/comms            Log a communication
POST   /api/py/vendors/{id}/contract         Upload contract (to Vercel Blob)
```

### 3.4 Payment calendar endpoint (api/routers/payments.py) — key query

```python
# GET /api/py/payments/calendar?wedding_id=...
# Returns all payments grouped by month, with vendor name joined

async def get_calendar(wedding_id: str):
    async with get_conn() as conn:
        rows = await conn.fetch("""
            SELECT
                p.*,
                v.name        AS vendor_name,
                v.category    AS vendor_category,
                v.contract_signed
            FROM payments p
            JOIN vendors v ON v.id = p.vendor_id
            WHERE p.wedding_id = $1
            ORDER BY p.due_date ASC NULLS LAST
        """, wedding_id)
        return rows
```

### 3.5 Budget summary endpoint (api/routers/budget.py) — key query

```python
# GET /api/py/budget/summary?wedding_id=...

async def get_summary(wedding_id: str):
    async with get_conn() as conn:
        row = await conn.fetchrow("""
            SELECT
                w.total_budget_cents,
                COALESCE(SUM(v.total_cost_cents), 0)            AS committed_cents,
                COALESCE(SUM(CASE WHEN p.status = 'paid'
                    THEN p.amount_cents END), 0)                 AS paid_cents,
                COALESCE(SUM(CASE WHEN p.due_date <= NOW() + INTERVAL '14 days'
                    AND p.status = 'upcoming'
                    THEN p.amount_cents END), 0)                 AS due_soon_cents
            FROM weddings w
            LEFT JOIN vendors v  ON v.wedding_id = w.id
            LEFT JOIN payments p ON p.wedding_id = w.id
            WHERE w.id = $1
            GROUP BY w.id
        """, wedding_id)
        return {
            "total_budget_cents": row["total_budget_cents"],
            "committed_cents":    row["committed_cents"],
            "paid_cents":         row["paid_cents"],
            "remaining_cents":    row["total_budget_cents"] - row["committed_cents"],
            "due_soon_cents":     row["due_soon_cents"],
        }
```

### 3.6 AI router (api/routers/ai.py) — key endpoints

```
POST /api/py/ai/draft-email       Draft a vendor outreach or follow-up email
POST /api/py/ai/next-actions      Surface top 3 urgent actions based on wedding state
POST /api/py/ai/suggest-vendors   Suggest vendor types still needed + search tips
POST /api/py/ai/chat              General wedding assistant chat (streaming)
```

All AI endpoints pull wedding context (vendors, payments, tasks) from the DB before calling the Anthropic API, so the model always has full situational awareness.

**AI service pattern (api/services/ai_service.py):**

```python
import anthropic
import os

client = anthropic.Anthropic(api_key=os.environ["ANTHROPIC_API_KEY"])

async def draft_vendor_email(vendor: dict, intent: str, wedding: dict) -> str:
    prompt = f"""
You are a wedding planning assistant helping {wedding['name']}.

Vendor: {vendor['name']} ({vendor['category']})
Contact: {vendor.get('contact_name', 'unknown')}
Intent: {intent}
Last contacted: {vendor.get('last_contacted_at', 'never')}

Draft a professional, warm email. Keep it concise (under 150 words).
Return only the email body, no subject line.
"""
    message = client.messages.create(
        model="claude-sonnet-4-6",
        max_tokens=400,
        messages=[{"role": "user", "content": prompt}]
    )
    return message.content[0].text

async def get_next_actions(wedding_context: dict) -> list[str]:
    # Pass full context: vendors, payments, tasks, days until wedding
    # Returns structured list of 3-5 prioritised action strings
    ...
```

---

## Phase 4 — Frontend (Next.js + Claude Design)

### 4.1 Design system principles

- Sidebar navigation (Desktop) / Bottom tabs (Mobile)
- Color coding: teal = confirmed/good, amber = pending/warning, red = urgent/overdue, gray = not started
- All money formatted as `$X,XXX` (divide cents by 100, `toLocaleString`)
- Partner avatars always shown — indicate who added/assigned something
- AI actions surface inline (not a separate chat page) — contextual nudges

### 4.2 Page build order

```
1. /login                        Auth page (email + password)
2. /invite/[token]               Partner invite acceptance
3. /dashboard                    Overview: stats + urgent tasks + vendor snapshot
4. /vendors                      Vendor hub list view
5. /vendors/[id]                 Vendor detail / profile card
6. /payments                     Unified payment calendar
7. /budget                       Budget breakdown by category
8. /tasks                        Timeline checklist
9. /guests                       Guest list + RSVP tracker
10. /comms                       Communications log
```

### 4.3 Shared API client (src/lib/api.ts)

```typescript
const BASE = '/api/py'

export async function apiFetch<T>(
  path: string,
  options?: RequestInit
): Promise<T> {
  const res = await fetch(`${BASE}${path}`, {
    headers: { 'Content-Type': 'application/json' },
    ...options,
  })
  if (!res.ok) throw new Error(await res.text())
  return res.json()
}

// Typed helpers
export const getVendors    = (weddingId: string) =>
  apiFetch<Vendor[]>(`/vendors?wedding_id=${weddingId}`)

export const getCalendar   = (weddingId: string) =>
  apiFetch<Payment[]>(`/payments/calendar?wedding_id=${weddingId}`)

export const getBudget     = (weddingId: string) =>
  apiFetch<BudgetSummary>(`/budget/summary?wedding_id=${weddingId}`)
```

### 4.4 Key component breakdown

```
components/
├── ui/
│   ├── Badge.tsx            -- status badges (confirmed, pending, due soon, etc.)
│   ├── Avatar.tsx           -- vendor initials circle (category → color mapping)
│   ├── MoneyDisplay.tsx     -- always formats from cents
│   └── AiNudge.tsx          -- the purple AI suggestion banner
├── vendors/
│   ├── VendorList.tsx       -- grouped list (confirmed / pending / needed)
│   ├── VendorRow.tsx        -- single row in the list
│   ├── VendorCard.tsx       -- full profile modal/drawer
│   ├── VendorNeeded.tsx     -- "still needed" section with Find with AI buttons
│   └── AddVendorForm.tsx    -- create/edit form
├── payments/
│   ├── PaymentCalendar.tsx  -- month-grouped payment list
│   ├── PaymentRow.tsx       -- single payment row
│   └── PaymentForm.tsx      -- add/edit payment on a vendor
└── layout/
    ├── Sidebar.tsx
    ├── MobileNav.tsx
    └── PageHeader.tsx
```

---

## Phase 5 — Auth & partner sharing

### 5.1 Flow

1. User signs up → creates a `wedding` record → becomes `owner`
2. Owner invites partner via email → generates `invite_token` on `users` table
3. Partner clicks link `/invite/[token]` → sets password → linked to same wedding
4. Both users share same `wedding_id` — all data is shared instantly
5. JWT contains `{ user_id, wedding_id, role }` — passed on every API request

### 5.2 Middleware pattern

```python
# api/auth.py
from fastapi import Depends, HTTPException, Header
from jose import jwt, JWTError
import os

def get_current_user(authorization: str = Header(...)):
    try:
        token = authorization.split(" ")[1]
        payload = jwt.decode(token, os.environ["JWT_SECRET"], algorithms=["HS256"])
        return payload   # { user_id, wedding_id, role }
    except (JWTError, IndexError):
        raise HTTPException(status_code=401, detail="Invalid token")

# Usage in any router:
# async def list_vendors(user=Depends(get_current_user)):
#     return await vendor_service.list(user["wedding_id"])
```

---

## Phase 6 — AI features (implementation details)

### 6.1 Endpoint: `/api/py/ai/next-actions`

Pulls current wedding state → asks Claude to return structured JSON → frontend renders as nudge cards on dashboard.

```python
context = {
    "days_until_wedding": (wedding_date - today).days,
    "vendors": [...],           # name, category, status, last_contacted_at
    "upcoming_payments": [...], # amount, due_date, vendor_name, contract_signed
    "incomplete_tasks": [...],  # title, due_date
    "budget_remaining_cents": ...,
}

system = """You are a wedding planning assistant. Given the wedding context,
return a JSON array of up to 5 urgent actions the couple should take this week.
Each action: { "priority": "urgent|soon|ok", "title": str, "detail": str, "category": str }
Return only valid JSON, no prose."""
```

### 6.2 Endpoint: `/api/py/ai/draft-email`

Request body:
```json
{
  "vendor_id": "uuid",
  "intent": "follow_up_no_reply | initial_inquiry | request_quote | confirm_booking | payment_confirmation"
}
```

### 6.3 Streaming chat (`/api/py/ai/chat`)

Use FastAPI `StreamingResponse` + Anthropic streaming SDK. Frontend uses `EventSource` or `fetch` with `ReadableStream`. System prompt includes full wedding context on every message.

### 6.4 Proactive nudge logic (background job / on-request)

Trigger nudges when:
- Payment due in ≤ 7 days AND status != 'paid'
- Vendor `last_contacted_at` > 7 days AND status = 'negotiating'
- Contract not signed AND payment due within 14 days
- Budget remaining < 10% of total AND unbooked vendors exist
- Days until wedding < 30 AND any required vendor not confirmed

---

## Phase 7 — Deployment checklist

### 7.1 Environment variables

```
DATABASE_URL=postgresql://...       # Neon connection string
JWT_SECRET=...                      # Random 32-char secret
ANTHROPIC_API_KEY=sk-ant-...
RESEND_API_KEY=re_...               # For email notifications
BLOB_READ_WRITE_TOKEN=...           # Vercel Blob (contract uploads)
NEXT_PUBLIC_API_URL=https://...
```

### 7.2 Vercel project settings

- Framework: Next.js
- Build command: `next build`
- Python runtime: enable via `vercel.json` functions config
- Add all env vars in Vercel dashboard
- Neon database: connect via Vercel integration (automatic `DATABASE_URL` injection)

### 7.3 Launch sequence

```
1. Provision Neon database
2. Run migrations (001 → 002 → 003)
3. Seed vendor_needed template rows for your wedding
4. Deploy to Vercel
5. Test auth flow (signup → invite partner)
6. Test vendor CRUD + payment creation
7. Verify payment calendar query returns correct grouped data
8. Test AI email draft endpoint
9. Set up Resend email for payment due alerts
```

---

## Open decisions (to revisit)

- [ ] Contract storage: Vercel Blob (simple) vs. linking to Google Drive (user already has files there)?
- [ ] "Vendor needed" list: fully customizable from day 1, or start with a fixed template?
- [ ] Realtime sync strategy: Postgres LISTEN/NOTIFY via a persistent connection, or polling every 30s (simpler for serverless)?
- [ ] Mobile app: PWA first, or native later?
- [ ] Guest list imports: manual entry only, or CSV import from the start?
- [ ] Payment reminders: email via Resend, or push notifications via PWA?
