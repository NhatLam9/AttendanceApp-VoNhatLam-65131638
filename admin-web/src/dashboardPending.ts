import { request } from './api'

export type PendingDashboard = {
  total: number
  leaveCount: number
  explanationCount: number
  items: { id: number; code: string; employeeName: string; kind: 'LEAVE' | 'EXPLAIN'; createdUtc: string }[]
}

export async function loadDashboardPending(token: string, signal: AbortSignal): Promise<PendingDashboard> {
  const response = await request('admin/dashboard/pending', {
    signal, headers: { Authorization: `Bearer ${token}` },
  })
  return response.json()
}
