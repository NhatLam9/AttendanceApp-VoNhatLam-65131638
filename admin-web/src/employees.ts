import { request } from './api'

export type Employee = {
  id: number
  employeeCode: string
  fullName: string
  username: string
  departmentId: number | null
  departmentName: string | null
  positionName: string | null
  roleCode: string | null
  roleName: string | null
  isLocked: boolean
}

export type EmployeeSort = 'employeeCode' | 'fullName' | 'departmentName'

export type EmployeeQuery = {
  page: number
  pageSize: number
  keyword: string
  departmentId?: number
  roleCode?: string
  isLocked?: boolean
  sortBy: EmployeeSort
  sortDirection: 'asc' | 'desc'
}

export type EmployeePage = {
  items: Employee[]
  page: number
  pageSize: number
  total: number
}

export type EmployeeFilters = {
  departments: { id: number; name: string }[]
  roles: { code: string; name: string }[]
}

export async function getEmployees(
  token: string, query: EmployeeQuery, signal: AbortSignal,
): Promise<EmployeePage> {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query)) {
    if (value !== undefined && value !== '') params.set(key, String(value))
  }

  return (await request(`employees?${params}`, {
    headers: { Authorization: `Bearer ${token}` },
    signal,
  })).json()
}

export async function getEmployeeFilters(token: string, signal: AbortSignal): Promise<EmployeeFilters> {
  return (await request('employees/filters', {
    headers: { Authorization: `Bearer ${token}` },
    signal,
  })).json()
}
