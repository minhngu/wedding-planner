# Vendor Router — Design Spec

**Date:** 2026-04-29  
**Scope:** `api/auth.py`, `api/models/vendor.py`, `api/services/vendor_service.py`, `api/routers/vendors.py`

---

## Context

First real feature module of Everly. Vendor hub is the highest-priority module. Auth is built as a minimal JWT decode dependency (no signup/invite flows yet — those come in Phase 5).

Contract storage decision is deferred: the `POST /{id}/contract` endpoint accepts a URL string (`contract_url`) rather than a file upload.

---

## Architecture

Router + service layer (B). Router handles HTTP only; service handles all DB queries via asyncpg. No repository pattern yet — may be introduced later.

---

## Files

| File | Role |
|---|---|
| `api/auth.py` | JWT decode dependency — `get_current_user` |
| `api/models/vendor.py` | Pydantic request/response schemas |
| `api/services/vendor_service.py` | All asyncpg queries |
| `api/routers/vendors.py` | Thin HTTP layer, delegates to service |

---

## Auth (`api/auth.py`)

Single function `get_current_user(authorization: str = Header(...)) -> dict`:
- Splits `Authorization: Bearer <token>`
- Decodes with `python-jose` using `JWT_SECRET` env var, algorithm `HS256`
- Returns `{ user_id, wedding_id, role }`
- Raises `HTTP 401` on any failure (missing header, invalid token, expired)

Used as `Depends(get_current_user)` on every vendor endpoint.

---

## Pydantic Schemas (`api/models/vendor.py`)

### Request models

**`VendorCreate`**
- Required: `name: str`, `category: str`
- Optional: `contact_name`, `contact_email`, `contact_phone`, `website_url`, `total_cost_cents: int | None`, `notes`

**`VendorUpdate`** — all fields optional (PATCH semantics)
- `name`, `category`, `status`, `contact_name`, `contact_email`, `contact_phone`, `website_url`, `total_cost_cents`, `notes`

**`PaymentCreate`**
- Required: `label: str`, `amount_cents: int`, `due_date: date`
- Optional: `is_estimated: bool = False`

**`PaymentUpdate`** — all optional
- `label`, `amount_cents`, `due_date`, `status`, `paid_at`, `is_estimated`

**`CommCreate`**
- Required: `direction: Literal['outbound', 'inbound']`, `summary: str`
- Optional: `contacted_at: datetime` (defaults to server time)

**`ContractUpdate`**
- Required: `contract_url: str`, `contract_signed: bool`

### Response models

**`VendorResponse`** — all vendor DB columns  
**`PaymentResponse`** — all payment DB columns  
**`CommResponse`** — all comms_log DB columns  
**`VendorDetailResponse`** — `VendorResponse` + `payments: list[PaymentResponse]` + `comms: list[CommResponse]`  
**`VendorListResponse`** — `vendors: list[VendorResponse]` + `vendor_needed: list[VendorNeededResponse]`

---

## Service Layer (`api/services/vendor_service.py`)

All functions are `async`. All queries include `AND wedding_id = $n` for tenancy isolation.

| Function | Behaviour |
|---|---|
| `list_vendors(wedding_id)` | Fetch all vendors + vendor_needed rows; return both |
| `get_vendor(id, wedding_id)` | Vendor + payments + comms; raise `404` if not found or wrong wedding |
| `create_vendor(wedding_id, data)` | Insert vendor; if `vendor_needed` row exists for category, set `dismissed=true` |
| `update_vendor(id, wedding_id, data)` | PATCH — skip `None` fields, always set `updated_at=NOW()` |
| `delete_vendor(id, wedding_id)` | Delete vendor; CASCADE removes payments + comms |
| `add_payment(vendor_id, wedding_id, data)` | Insert payment row |
| `update_payment(vendor_id, payment_id, wedding_id, data)` | PATCH payment; if `status='paid'` and `paid_at` not provided, auto-set `paid_at=today` |
| `log_comm(vendor_id, wedding_id, data)` | Append to comms_log; also set `vendors.last_contacted_at=NOW()` |
| `update_contract(vendor_id, wedding_id, data)` | Update `contract_url` + `contract_signed` on vendor |

---

## Router (`api/routers/vendors.py`)

All endpoints use `user = Depends(get_current_user)` and pass `user["wedding_id"]` to the service.

| Method | Path | Handler |
|---|---|---|
| `GET` | `/` | `list_vendors` → `VendorListResponse` |
| `POST` | `/` | `create_vendor` → `VendorResponse` (201) |
| `GET` | `/{id}` | `get_vendor` → `VendorDetailResponse` |
| `PATCH` | `/{id}` | `update_vendor` → `VendorResponse` |
| `DELETE` | `/{id}` | `delete_vendor` → `204 No Content` |
| `POST` | `/{id}/payments` | `add_payment` → `PaymentResponse` (201) |
| `PATCH` | `/{id}/payments/{pid}` | `update_payment` → `PaymentResponse` |
| `POST` | `/{id}/comms` | `log_comm` → `CommResponse` (201) |
| `PATCH` | `/{id}/contract` | `update_contract` → `VendorResponse` |

---

## Error handling

- `404` — vendor/payment not found, or belongs to different wedding
- `401` — missing or invalid JWT
- `422` — Pydantic validation failure (FastAPI default)
- No custom error wrapper needed at this stage

---

## Out of scope

- File upload for contracts (deferred — URL string accepted instead)
- Auth signup/invite flows (Phase 5)
- Payment status auto-update cron (e.g. overdue detection) — handled by query logic later
