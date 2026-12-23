import { request, ApiError } from './api'

export type AuditRow = {
  id: number
  actorEmployeeId: number | null
  actorCode: string | null
  actorName: string | null
  action: string
  tableName: string
  recordId: number | null
  actionUtc: string
  ipAddress: string | null
}

type Snapshot = Record<string, string | number | boolean | null>
export type AuditDetail = { id: number; before: Snapshot | null; after: Snapshot | null }
export type AuditQuery = {
  page: number; pageSize: number; keyword?: string; action?: string
  tableName?: string; recordId?: string; from?: string; to?: string
}
export type AuditPage = { items: AuditRow[]; total: number; page: number; pageSize: number }

export async function listAuditLogs(accessToken: string, filters: AuditQuery, signal: AbortSignal): Promise<AuditPage> {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(filters)) {
    if (value !== undefined && value !== '') params.set(key, String(value))
  }
  const response = await request(`admin/audit-logs?${params}`, {
    headers: { Authorization: `Bearer ${accessToken}` }, signal, cache: 'no-store',
  })
  return response.json()
}

export async function getAuditDetail(accessToken: string, id: number, signal: AbortSignal): Promise<AuditDetail> {
  const response = await request(`admin/audit-logs/${id}`, {
    headers: { Authorization: `Bearer ${accessToken}` }, signal, cache: 'no-store',
  })
  return response.json()
}

export function auditError(error: unknown) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return 'Chỉ nhân sự và quản trị hệ thống được xem nhật ký.'
    if (error.status === 404) return 'Không tìm thấy nhật ký.'
    if (error.status === 400) return 'Bộ lọc không hợp lệ. Vui lòng kiểm tra lại.'
  }
  return 'Không tải được nhật ký. Vui lòng thử lại.'
}
