import { ApiError, request } from './api'

export type DepartmentInput = { code: string; name: string }
export type Department = DepartmentInput & { id: number; employeeCount: number }
export type DepartmentQuery = { page: number; pageSize: number; keyword: string }
export type DepartmentPage = { items: Department[]; page: number; pageSize: number; total: number }

export async function getDepartments(token: string, query: DepartmentQuery, signal: AbortSignal): Promise<DepartmentPage> {
  const params = new URLSearchParams({
    page: String(query.page),
    pageSize: String(query.pageSize),
    keyword: query.keyword,
  })
  const response = await request(`departments?${params}`, { headers: { Authorization: `Bearer ${token}` }, signal })
  return response.json()
}

export async function saveDepartment(token: string, input: DepartmentInput, id?: number) {
  await request(id === undefined ? 'departments' : `departments/${id}`, {
    method: id === undefined ? 'POST' : 'PUT',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(input),
  })
}

export async function removeDepartment(token: string, id: number) {
  await request(`departments/${id}`, { method: 'DELETE', headers: { Authorization: `Bearer ${token}` } })
}

export async function departmentError(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return 'Bạn không có quyền quản lý phòng ban.'
    if (error.status === 404) return 'Phòng ban không còn trong danh sách.'
    if (error.status === 400 || error.status === 409) {
      const problem: { detail?: string; errors?: Record<string, string[]> } | null =
        await error.response.json().catch(() => null)
      if (problem?.detail) return problem.detail
      if (problem?.errors) return Object.values(problem.errors).flat().join(' ')
    }
  }
  return fallback
}
