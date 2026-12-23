const builtInNames: Record<string, string> = {
  ADMIN: 'Quản trị hệ thống',
  HR: 'Quản lý nhân sự',
  MANAGER: 'Quản lý phòng ban',
  EMPLOYEE: 'Nhân viên',
}

export function roleDisplayName(code: string | null | undefined, name?: string | null): string {
  return (code && Object.hasOwn(builtInNames, code) ? builtInNames[code] : name ?? code) || '—'
}
