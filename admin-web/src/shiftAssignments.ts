import { ApiError, request } from './api'

export type DateRange = { from: string; to: string }
export type AssignmentFilters = DateRange & { keyword?: string; departmentId?: number; shiftId?: number; locationId?: number }
export type AssignmentDetailFilters = Pick<AssignmentFilters, 'shiftId' | 'locationId'>
export type AssignmentQuery = AssignmentFilters & { page: number; pageSize: number }
export type AssignmentInput = DateRange & {
  employeeId?: number
  departmentId?: number
  shiftId: number
  locationId: number
  weekdaysOnly: boolean
}

export type AssignmentUpdate = { workDate: string; shiftId: number; locationId: number }

export type Assignment = {
  id: number
  workDate: string
  employeeCode: string
  employeeName: string
  departmentName: string | null
  shiftId: number
  shiftName: string
  startTime: string
  endTime: string
  locationId: number
  locationName: string
}

type NamedOption = { id: number; name: string }
export type AssignmentOptions = {
  departments: NamedOption[]
  shifts: (NamedOption & { code: string; startTime: string; endTime: string })[]
  locations: NamedOption[]
}
export type AssignmentEmployee = NamedOption & { code: string }
export type AssignmentPage = { items: Assignment[]; page: number; pageSize: number; total: number }

function headers(token: string) {
  return { Authorization: `Bearer ${token}` }
}

export async function listAssignments(token: string, query: AssignmentQuery, signal: AbortSignal): Promise<AssignmentPage> {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query)) {
    if (value !== undefined && value !== '') params.set(key, String(value))
  }
  return (await request(`shift-assignments?${params}`, { headers: headers(token), signal })).json()
}

export async function listAssignmentOptions(token: string, signal: AbortSignal): Promise<AssignmentOptions> {
  return (await request('shift-assignments/options', { headers: headers(token), signal })).json()
}

export async function listAssignmentEmployees(token: string, keyword: string, signal: AbortSignal): Promise<AssignmentEmployee[]> {
  const params = new URLSearchParams({ keyword })
  return (await request(`shift-assignments/employees?${params}`, { headers: headers(token), signal })).json()
}

export async function saveAssignments(token: string, input: AssignmentInput): Promise<{ count: number }> {
  return (await request('shift-assignments', {
    method: 'POST',
    headers: { ...headers(token), 'Content-Type': 'application/json' },
    body: JSON.stringify(input),
  })).json()
}

export async function updateAssignment(token: string, id: number, input: AssignmentUpdate): Promise<void> {
  await request(`shift-assignments/${id}`, {
    method: 'PUT',
    headers: { ...headers(token), 'Content-Type': 'application/json' },
    body: JSON.stringify(input),
  })
}

export async function removeAssignment(token: string, id: number): Promise<void> {
  await request(`shift-assignments/${id}`, { method: 'DELETE', headers: headers(token) })
}

export async function assignmentError(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return 'Bạn không có quyền phân ca trong phạm vi này.'
    if (error.status === 400 || error.status === 404 || error.status === 409) {
      const problem: { detail?: string; errors?: Record<string, string[]> } | null =
        await error.response.json().catch(() => null)
      if (problem?.detail) return problem.detail
      if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
    }
  }
  return fallback
}

export function todayInVietnam() {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts()
  const part = (type: string) => parts.find((value) => value.type === type)?.value
  return `${part('year')}-${part('month')}-${part('day')}`
}

export function addDays(date: string, days: number) {
  const value = new Date(`${date}T00:00:00Z`)
  value.setUTCDate(value.getUTCDate() + days)
  return value.toISOString().slice(0, 10)
}

export function weekRange(date: string): DateRange {
  const day = new Date(`${date}T00:00:00Z`).getUTCDay()
  const from = addDays(date, -((day + 6) % 7))
  return { from, to: addDays(from, 6) }
}

export async function listAssignmentWeek(token: string, query: AssignmentQuery, signal: AbortSignal): Promise<AssignmentPage> {
  const first = await listAssignments(token, { ...query, page: 1, pageSize: 100 }, signal)
  const items = new Map(first.items.map((item) => [item.id, item]))
  const lastPage = Math.ceil(first.total / first.pageSize)
  for (let page = 2; page <= lastPage; page++) {
    const part = await listAssignments(token, { ...query, page, pageSize: first.pageSize }, signal)
    for (const item of part.items) items.set(item.id, item)
  }
  return { ...first, items: [...items.values()], total: items.size }
}

export function currentDateRange(period: 'week' | 'month'): DateRange {
  const today = new Date(`${todayInVietnam()}T00:00:00Z`)
  const iso = (date: Date) => date.toISOString().slice(0, 10)
  if (period === 'month') {
    const year = today.getUTCFullYear()
    const month = today.getUTCMonth()
    return { from: iso(new Date(Date.UTC(year, month, 1))), to: iso(new Date(Date.UTC(year, month + 1, 0))) }
  }
  return weekRange(iso(today))
}

export function validAssignmentRange(from: string, to: string) {
  const days = (Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86400000
  return days >= 0 && days < 31
}
