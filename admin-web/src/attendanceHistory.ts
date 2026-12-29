import { request } from './api'
import type { DateRange } from './shiftAssignments'

export type CheckInStatus = 'OnTime' | 'Late'

export type HistoryFilters = {
  keyword?: string
  checkInStatus?: CheckInStatus | 'Missing' | 'OnLeave'
}

export type AttendanceHistoryQuery = DateRange & HistoryFilters & { includeScheduled: boolean }

type AttendancePunch = {
  checkTime: string
  status: CheckInStatus | 'EarlyLeave'
  lateMinutes: number
  isAdjusted?: boolean
}

export type AttendanceShift = {
  id: number
  workDate: string
  employeeCode: string
  employeeName: string
  shiftName: string
  startTime: string
  endTime: string
  locationName: string
  isOnLeave: boolean
  hasStarted: boolean
  checkIn: AttendancePunch | null
  checkOut: AttendancePunch | null
}

function historyParams(query: AttendanceHistoryQuery) {
  const params = new URLSearchParams({ from: query.from, to: query.to })
  if (query.includeScheduled) params.set('includeScheduled', 'true')
  if (query.keyword) params.set('keyword', query.keyword)
  if (query.checkInStatus) params.set('checkInStatus', query.checkInStatus)
  return params
}

export async function listAttendanceHistory(token: string, query: AttendanceHistoryQuery, signal: AbortSignal):
Promise<AttendanceShift[]> {
  const response = await request(`attendance-history?${historyParams(query)}`, {
    headers: { Authorization: `Bearer ${token}` }, signal,
  })
  return response.json()
}

export type AttendanceReportFormat = 'pdf' | 'xlsx'
export type AttendanceReportPeriod = 'week' | 'month'

export async function downloadAttendanceReport(token: string, query: AttendanceHistoryQuery, format: AttendanceReportFormat) {
  const response = await request(`attendance-history/export/${format}?${historyParams(query)}`, {
    headers: { Authorization: `Bearer ${token}` },
  })
  saveAttendanceFile(await response.blob(), `cham-cong-${query.from}-${query.to}.${format}`)
}

export async function downloadAttendanceMatrix(
  token: string, period: AttendanceReportPeriod, date: string, keyword: string, range: DateRange, format: AttendanceReportFormat,
  { summary = false, departmentId }: { summary?: boolean; departmentId?: number } = {},
) {
  const params = new URLSearchParams({ period, date })
  if (keyword) params.set('keyword', keyword)
  if (summary) params.set('summary', 'true')
  if (departmentId !== undefined) params.set('departmentId', String(departmentId))
  const response = await request(`attendance-history/matrix/${format}?${params}`, {
    headers: { Authorization: `Bearer ${token}` },
  })
  const fileName = summary ? `tong-hop-cong-thang-${range.from.slice(0, 7)}.pdf`
    : `lich-su-in-out-${range.from}-${range.to}.${format}`
  saveAttendanceFile(await response.blob(), fileName)
}

function saveAttendanceFile(blob: Blob, filename: string) {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  document.body.append(link)
  link.click()
  link.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 1_000)
}
