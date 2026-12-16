import { request } from './api'
import type { DateRange } from './shiftAssignments'

export type CheckInStatus = 'OnTime' | 'Late'

export type HistoryFilters = {
  keyword?: string
  checkInStatus?: CheckInStatus | 'OnLeave'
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
) {
  const params = new URLSearchParams({ period, date })
  if (keyword) params.set('keyword', keyword)
  const response = await request(`attendance-history/matrix/${format}?${params}`, {
    headers: { Authorization: `Bearer ${token}` },
  })
  saveAttendanceFile(await response.blob(), `lich-su-in-out-${range.from}-${range.to}.${format}`)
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
