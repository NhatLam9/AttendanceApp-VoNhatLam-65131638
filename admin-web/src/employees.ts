import { ApiError, request } from './api'

export type Employee = {
  id: number
  employeeCode: string
  fullName: string
  username: string
  email: string | null
  phone: string | null
  departmentId: number | null
  departmentName: string | null
  positionId: number | null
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
  positionId?: number
  roleCode?: string
  isLocked?: boolean
  sortBy: EmployeeSort
  sortDirection: 'asc' | 'desc'
}

export type EmployeeDetailFilters = Pick<EmployeeQuery, 'departmentId' | 'positionId'>

export type EmployeePage = {
  items: Employee[]
  page: number
  pageSize: number
  total: number
}

export type EmployeeFilters = {
  departments: { id: number; name: string }[]
  roles: { id: number; code: string; name: string; requiredPosition: { code: string; name: string } | null }[]
  positions: { id: number; code: string; name: string }[]
}

export type EmployeeProfileInput = {
  fullName: string
  roleId: number
  departmentId?: number | null
  positionId?: number | null
  email?: string | null
  phone?: string | null
}

export type CreateEmployeeInput = EmployeeProfileInput & {
  employeeCode?: string
  username: string
  password: string
}

export type EmployeeDetails = Required<EmployeeProfileInput> & {
  id: number
  employeeCode: string
  username: string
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

export async function createEmployee(
  token: string, input: CreateEmployeeInput,
): Promise<{ id: number; employeeCode: string }> {
  return (await request('employees', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(input),
  })).json()
}

export async function getEmployee(token: string, id: number): Promise<EmployeeDetails> {
  return (await request(`employees/${id}`, { headers: { Authorization: `Bearer ${token}` } })).json()
}

export async function updateEmployee(token: string, id: number, input: EmployeeProfileInput) {
  await employeeMutation(token, `employees/${id}`, 'PUT', input)
}

export async function setEmployeeLocked(token: string, id: number, isLocked: boolean) {
  await employeeMutation(token, `employees/${id}/lock`, 'PATCH', { isLocked })
}

export async function resetEmployeePassword(token: string, id: number, password: string) {
  await employeeMutation(token, `employees/${id}/password`, 'PUT', { password })
}

export async function removeEmployee(token: string, id: number) {
  await employeeMutation(token, `employees/${id}`, 'DELETE')
}

async function employeeMutation(token: string, path: string, method: string, body?: object) {
  await request(path, {
    method,
    headers: body
      ? { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }
      : { Authorization: `Bearer ${token}` },
    body: body && JSON.stringify(body),
  })
}

export async function employeeActionError(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return 'Bạn không có quyền thực hiện thao tác này.'
    if (error.status === 404) return 'Hồ sơ nhân viên không còn trong danh sách.'
    if (error.status === 400 || error.status === 409) {
      const problem: { detail?: string; errors?: Record<string, string[]> } | null =
        await error.response.json().catch(() => null)
      if (problem?.detail) return problem.detail
      if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
    }
  }
  return fallback
}
