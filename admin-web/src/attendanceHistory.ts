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

export async function listAttendanceHistory(token: string, query: AttendanceHistoryQuery, signal: AbortSignal):
Promise<AttendanceShift[]> {
  const params = new URLSearchParams({ from: query.from, to: query.to })
  if (query.includeScheduled) params.set('includeScheduled', 'true')
  if (query.keyword) params.set('keyword', query.keyword)
  if (query.checkInStatus) params.set('checkInStatus', query.checkInStatus)
  const response = await request(`attendance-history?${params}`, { headers: { Authorization: `Bearer ${token}` }, signal })
  return response.json()
}
