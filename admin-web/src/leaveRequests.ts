import { ApiError, request } from './api'

export const leaveStatuses = {
  Pending: { label: 'Chờ duyệt', color: 'gold' },
  Approved: { label: 'Đã duyệt', color: 'green' },
  Rejected: { label: 'Từ chối', color: 'red' },
  Cancelled: { label: 'Đã hủy', color: 'default' },
}

type LeaveStatus = keyof typeof leaveStatuses

export type LeaveRequest = {
  id: number
  requestCode: string
  employeeCode: string
  employeeName: string
  departmentName: string | null
  fromDate: string
  toDate: string
  leaveDays: number
  reason: string
  status: LeaveStatus
  rejectReason: string | null
  reviewerName: string | null
}

export type LeaveQuery = { page: number; pageSize: number; status?: LeaveStatus; keyword?: string }
type LeavePage = { items: LeaveRequest[]; page: number; pageSize: number; total: number }

const endpoint = 'admin/leave-requests'

export async function listLeaveRequests(accessToken: string, filters: LeaveQuery, signal: AbortSignal): Promise<LeavePage> {
  const query = new URLSearchParams({ page: String(filters.page), pageSize: String(filters.pageSize) })
  if (filters.status) query.set('status', filters.status)
  if (filters.keyword) query.set('keyword', filters.keyword)
  const response = await request(`${endpoint}?${query}`, {
    headers: { Authorization: `Bearer ${accessToken}` },
    signal,
  })
  return response.json()
}

export async function reviewLeaveRequest(accessToken: string, id: number, reason?: string): Promise<void> {
  const action = reason === undefined ? 'approve' : 'reject'
  await request(`${endpoint}/${id}/${action}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
    body: reason === undefined ? undefined : JSON.stringify({ reason }),
  })
}

export async function leaveError(failure: unknown, fallback: string) {
  if (!(failure instanceof ApiError)) return fallback
  if (failure.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
  if (failure.status === 403) return 'Tài khoản của bạn không có quyền xử lý đơn trong phạm vi này.'
  if (![400, 404, 409].includes(failure.status)) return fallback
  const problem: { detail?: string; errors?: Record<string, string[]> } | null =
    await failure.response.json().catch(() => null)
  if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
  return problem?.detail ?? fallback
}
