import type { AssignmentDetailFilters } from './shiftAssignments'
import type { EmployeeDetailFilters } from './employees'

export const catalogKinds = ['departments', 'positions', 'request-types'] as const
export const configurationKinds = ['shifts', 'work-locations'] as const

type CatalogSection = { section: 'catalog'; kind: typeof catalogKinds[number] }
type ConfigurationSection = { section: 'configuration'; kind: typeof configurationKinds[number] }
export type CatalogRoute = CatalogSection | ConfigurationSection

export type AdminRoute =
  | { section: 'account' }
  | { section: 'dashboard' }
  | { section: 'permissions' }
  | { section: 'reports'; export?: boolean }
  | { section: 'attendance-history'; report?: boolean }
  | { section: 'leave-requests'; keyword?: string }
  | { section: 'explanations'; keyword?: string }
  | { section: 'audit-logs' }
  | { section: 'employees'; filters?: EmployeeDetailFilters }
  | { section: 'assignments'; filters?: AssignmentDetailFilters; create?: boolean }
  | CatalogRoute

export const accountRoute: AdminRoute = { section: 'account' }

function readId(params: URLSearchParams, name: string) {
  const value = params.get(name)
  if (!value || !/^[1-9]\d*$/.test(value)) return undefined
  const id = Number(value)
  return Number.isSafeInteger(id) ? id : undefined
}

export function readAdminRoute(hash = window.location.hash): AdminRoute {
  const [path, query] = hash.slice(1).split('?', 2)
  const [section, kind, extra] = path.split('/')
  if (extra !== undefined) return accountRoute
  const params = new URLSearchParams(query)

  switch (section) {
    case 'dashboard':
    case 'permissions':
      return { section }
    case 'attendance-history':
      return { section, report: params.get('report') === '1' }
    case 'reports':
      return { section, export: params.get('export') === '1' }
    case 'leave-requests':
    case 'explanations':
      return { section, keyword: params.get('keyword')?.slice(0, 150) || undefined }
    case 'audit-logs':
      return { section }
    case 'employees':
      return { section, filters: { departmentId: readId(params, 'departmentId'), positionId: readId(params, 'positionId') } }
    case 'assignments':
      return { section, create: params.get('create') === '1', filters: { shiftId: readId(params, 'shiftId'), locationId: readId(params, 'locationId') } }
    case 'catalog':
      return { section, kind: catalogKinds.find((item) => item === kind) ?? catalogKinds[0] }
    case 'configuration':
      return { section, kind: configurationKinds.find((item) => item === kind) ?? configurationKinds[0] }
    default:
      return accountRoute
  }
}

export function adminRouteHash(route: AdminRoute): string {
  if ('kind' in route) return `#${route.section}/${route.kind}`
  const params = new URLSearchParams()
  if (route.section === 'reports' && route.export) params.set('export', '1')
  if ((route.section === 'leave-requests' || route.section === 'explanations') && route.keyword) params.set('keyword', route.keyword)
  if (route.section === 'assignments' && route.create) params.set('create', '1')
  if (route.section === 'attendance-history' && route.report) params.set('report', '1')
  if ('filters' in route) {
    for (const [key, id] of Object.entries(route.filters ?? {})) {
      if (id !== undefined) params.set(key, String(id))
    }
  }
  return `#${route.section}${params.size ? `?${params}` : ''}`
}

const requiredGrants: Record<AdminRoute['section'], string[]> = {
  account: [],
  dashboard: ['dashboard.view'],
  reports: ['attendance.view', 'attendance.export'],
  employees: ['employees.manage'],
  catalog: ['catalog.manage', 'departments.all'],
  configuration: ['configuration.manage', 'departments.all'],
  assignments: ['assignments.view'],
  'attendance-history': ['attendance.view'],
  'leave-requests': ['leave.view'],
  explanations: ['explanations.view'],
  'audit-logs': ['audit.view', 'departments.all'],
  permissions: ['permissions.manage'],
}

export function canOpenRoute(route: AdminRoute, permissions: readonly string[]) {
  return requiredGrants[route.section].every((key) => permissions.includes(key))
}

export function hasAdminAccess(permissions: readonly string[]) {
  return Object.entries(requiredGrants).some(([section, keys]) =>
    section !== 'account' && keys.every((key) => permissions.includes(key)))
}

export function routeForPermissions(route: AdminRoute, permissions: readonly string[]): AdminRoute {
  if (canOpenRoute(route, permissions)) return route
  const dashboard = { section: 'dashboard' } as const
  return canOpenRoute(dashboard, permissions) ? dashboard : accountRoute
}
