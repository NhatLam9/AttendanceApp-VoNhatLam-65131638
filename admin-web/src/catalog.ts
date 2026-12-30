import { ApiError, request } from './api'

export const employeeCatalogs = {
  departments: { label: 'Phòng ban', noun: 'phòng ban' },
  positions: { label: 'Chức vụ', noun: 'chức vụ' },
  'request-types': { label: 'Loại đơn', noun: 'loại đơn' },
  shifts: { label: 'Ca làm việc', noun: 'ca làm việc' },
  'work-locations': { label: 'Điểm chấm công', noun: 'điểm chấm công' },
} as const

export type CatalogKind = keyof typeof employeeCatalogs

export type CatalogDetailKind = Exclude<CatalogKind, 'request-types'>

export type CatalogInput = {
  code?: string
  name: string
  deductLeave?: boolean
  startTime?: string
  endTime?: string
  lateGraceMin?: number
  earlyLeaveGraceMin?: number
  address?: string
  latitude?: number
  longitude?: number
  radiusM?: number
  wifiSsid?: string
  wifiBssid?: string
}
export type CatalogEntry = CatalogInput & {
  id: number
  employeeCount?: number
  requestCount?: number
  assignmentCount?: number
}
export type CatalogQuery = { page: number; pageSize: number; keyword: string }
export type CatalogResult = { items: CatalogEntry[]; page: number; pageSize: number; total: number }
export type QrNoticeResult = { queued: number } | { error: string }

export async function notifyQrAttendance(id: number, token: string): Promise<QrNoticeResult> {
  try {
    const response = await request(`work-locations/${id}/qr/notify`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
    })
    return await response.json()
  } catch (failure) {
    if (failure instanceof ApiError && failure.status === 503) {
      return { error: 'Backend chưa cấu hình Firebase để gửi thông báo đẩy.' }
    }
    return { error: await catalogError('work-locations', failure, 'Không thể gửi thông báo QR.') }
  }
}

export function catalogEntryLabel(entry: CatalogEntry) {
  return entry.code ? `${entry.code} · ${entry.name}` : entry.name
}

export function timeWithSeconds(value: string) {
  return value.length === 5 ? `${value}:00` : value
}

export async function getCatalog(kind: CatalogKind, token: string, query: CatalogQuery, signal: AbortSignal): Promise<CatalogResult> {
  const params = new URLSearchParams({
    page: String(query.page),
    pageSize: String(query.pageSize),
    keyword: query.keyword,
  })
  const response = await request(`${kind}?${params}`, { headers: { Authorization: `Bearer ${token}` }, signal })
  return response.json()
}

export async function getRequestTemplate(token: string, id: number, signal: AbortSignal): Promise<Blob> {
  const response = await request(`request-types/${id}/template.pdf`, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/pdf' },
    signal,
  })
  const file = await response.blob()
  if (file.type !== 'application/pdf') throw new Error('Expected a PDF template')
  return file
}

export async function saveCatalogEntry(kind: CatalogKind, token: string, input: CatalogInput, id?: number) {
  await request(id === undefined ? kind : `${kind}/${id}`, {
    method: id === undefined ? 'POST' : 'PUT',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(input),
  })
}

export async function removeCatalogEntry(kind: CatalogKind, token: string, id: number) {
  await request(`${kind}/${id}`, { method: 'DELETE', headers: { Authorization: `Bearer ${token}` } })
}

export async function catalogError(kind: CatalogKind, error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return `Bạn không có quyền quản lý ${employeeCatalogs[kind].noun}.`
    if (error.status === 404) return `${employeeCatalogs[kind].label} không còn trong danh sách.`
    if (error.status === 400 || error.status === 409) {
      const problem: { detail?: string; errors?: Record<string, string[]> } | null =
        await error.response.json().catch(() => null)
      if (problem?.detail) return problem.detail
      if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
    }
  }
  return fallback
}
