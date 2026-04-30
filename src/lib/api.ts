const BASE = '/api/py'

export async function apiFetch<T>(path: string, options?: RequestInit): Promise<T> {
  const res = await fetch(`${BASE}${path}`, {
    headers: { 'Content-Type': 'application/json' },
    ...options,
  })
  if (!res.ok) throw new Error(await res.text())
  return res.json()
}

export interface Vendor {
  id: string
  wedding_id: string
  name: string
  category: string
  status: string
  contact_name?: string
  contact_email?: string
  total_cost_cents?: number
  contract_signed: boolean
}

export interface Payment {
  id: string
  vendor_id: string
  wedding_id: string
  vendor_name: string
  vendor_category: string
  label: string
  amount_cents: number
  due_date: string
  status: string
  paid_at?: string
  is_estimated: boolean
}

export interface BudgetSummary {
  total_budget_cents: number
  committed_cents: number
  paid_cents: number
  remaining_cents: number
  due_soon_cents: number
}

export const getVendors  = (weddingId: string) => apiFetch<Vendor[]>(`/vendors?wedding_id=${weddingId}`)
export const getCalendar = (weddingId: string) => apiFetch<Payment[]>(`/payments/calendar?wedding_id=${weddingId}`)
export const getBudget   = (weddingId: string) => apiFetch<BudgetSummary>(`/budget/summary?wedding_id=${weddingId}`)
