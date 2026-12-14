import { request } from './api'
import type { DateRange } from './shiftAssignments'

export type CheckInStatus = 'OnTime' | 'Late'

export type HistoryFilters = {
  keyword?: string
  checkInStatus?: CheckInStatus
}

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
  checkIn: AttendancePunch | null
  checkOut: AttendancePunch | null
}

export async function listAttendanceHistory(token: string, query: DateRange & HistoryFilters, signal: AbortSignal):
Promise<AttendanceShift[]> {
  const params = new URLSearchParams({ from: query.from, to: query.to })
  if (query.keyword) params.set('keyword', query.keyword)
  if (query.checkInStatus) params.set('checkInStatus', query.checkInStatus)
  const response = await request(`attendance-history?${params}`, { headers: { Authorization: `Bearer ${token}` }, signal })
  return response.json()
}
