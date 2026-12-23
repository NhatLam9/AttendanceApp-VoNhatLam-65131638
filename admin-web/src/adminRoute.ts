import type { AssignmentDetailFilters } from './shiftAssignments'
import type { EmployeeDetailFilters } from './employees'

export const catalogKinds = ['departments', 'positions', 'request-types'] as const
export const configurationKinds = ['shifts', 'work-locations'] as const

type CatalogSection = { section: 'catalog'; kind: typeof catalogKinds[number] }
type ConfigurationSection = { section: 'configuration'; kind: typeof configurationKinds[number] }
export type CatalogRoute = CatalogSection | ConfigurationSection

export type AdminRoute =
  | { section: 'account' }
  | { section: 'attendance-history' }
  | { section: 'leave-requests' }
  | { section: 'explanations' }
  | { section: 'audit-logs' }
  | { section: 'employees'; filters?: EmployeeDetailFilters }
  | { section: 'assignments'; filters?: AssignmentDetailFilters }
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
    case 'attendance-history':
    case 'leave-requests':
      return { section }
    case 'explanations':
    case 'audit-logs':
      return { section }
    case 'employees':
      return { section, filters: { departmentId: readId(params, 'departmentId'), positionId: readId(params, 'positionId') } }
    case 'assignments':
      return { section, filters: { shiftId: readId(params, 'shiftId'), locationId: readId(params, 'locationId') } }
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
  if ('filters' in route) {
    for (const [key, id] of Object.entries(route.filters ?? {})) {
      if (id !== undefined) params.set(key, String(id))
    }
  }
  return `#${route.section}${params.size ? `?${params}` : ''}`
}

export function canViewAuditLogs(role?: string): boolean {
  return role === 'ADMIN' || role === 'HR'
}

export function routeForRole(route: AdminRoute, role?: string): AdminRoute {
  switch (route.section) {
    case 'account':
    case 'assignments':
    case 'attendance-history':
    case 'leave-requests':
    case 'explanations':
      return route
    case 'audit-logs':
      return canViewAuditLogs(role) ? route : accountRoute
    default:
      return role === 'ADMIN' ? route : accountRoute
  }
}
