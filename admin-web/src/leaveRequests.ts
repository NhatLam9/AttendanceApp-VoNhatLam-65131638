import { ApiError, request } from './api'

export const requestStatuses = {
  Pending: { label: 'Chờ duyệt', color: 'gold' },
  Approved: { label: 'Đã duyệt', color: 'green' },
  Rejected: { label: 'Từ chối', color: 'red' },
  Cancelled: { label: 'Đã hủy', color: 'default' },
}

type RequestStatus = keyof typeof requestStatuses

type ReviewRequestSummary = {
  id: number
  employeeId: number
  requiresHr: boolean
  requestCode: string
  createdUtc: string
  employeeCode: string
  employeeName: string
  departmentName: string | null
  reason: string
  status: RequestStatus
  rejectReason: string | null
  reviewerName: string | null
}

export type LeaveRequest = ReviewRequestSummary & {
  fromDate: string
  toDate: string
  leaveDays: number
}

export type ExplanationRequest = ReviewRequestSummary & {
  workDate: string
  shiftName: string | null
  startTime: string | null
  endTime: string | null
  checkType: 'IN' | 'OUT'
  requestedUtc: string
  requestedOutUtc?: string | null
  checkInUtc: string | null
  checkOutUtc: string | null
}

export type ReviewRequest = LeaveRequest | ExplanationRequest
export type ReviewKind = 'leave' | 'explanation'
export type ReviewQuery = {
  page: number
  pageSize: number
  status?: RequestStatus
  keyword?: string
  departmentId?: number
  from?: string
  to?: string
}
type ReviewPage = { items: ReviewRequest[]; page: number; pageSize: number; total: number }

const endpoints: Record<ReviewKind, string> = { leave: 'admin/leave-requests', explanation: 'admin/explanations' }

export async function listReviewRequests(kind: ReviewKind, accessToken: string, filters: ReviewQuery, signal: AbortSignal): Promise<ReviewPage> {
  const query = new URLSearchParams({ page: String(filters.page), pageSize: String(filters.pageSize) })
  if (filters.status) query.set('status', filters.status)
  if (filters.keyword) query.set('keyword', filters.keyword)
  if (filters.departmentId !== undefined) query.set('departmentId', String(filters.departmentId))
  if (filters.from) query.set('from', filters.from)
  if (filters.to) query.set('to', filters.to)
  const response = await request(`${endpoints[kind]}?${query}`, {
    headers: { Authorization: `Bearer ${accessToken}` },
    signal,
  })
  return response.json()
}

export async function loadExplanationEvidence(accessToken: string, id: number, signal: AbortSignal): Promise<Blob> {
  const response = await request(`admin/explanations/${id}/evidence`, {
    headers: { Authorization: `Bearer ${accessToken}` },
    signal,
  })
  return response.blob()
}

export async function reviewRequest(kind: ReviewKind, accessToken: string, id: number, reason?: string): Promise<void> {
  const action = reason === undefined ? 'approve' : 'reject'
  await request(`${endpoints[kind]}/${id}/${action}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
    body: reason === undefined ? undefined : JSON.stringify({ reason }),
  })
}

export async function reviewError(failure: unknown, fallback: string) {
  if (!(failure instanceof ApiError)) return fallback
  if (failure.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
  if (failure.status === 403) return 'Tài khoản của bạn không có quyền xử lý đơn trong phạm vi này.'
  if (![400, 404, 409].includes(failure.status)) return fallback
  const problem: { detail?: string; errors?: Record<string, string[]> } | null =
    await failure.response.json().catch(() => null)
  if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
  return problem?.detail ?? fallback
}
