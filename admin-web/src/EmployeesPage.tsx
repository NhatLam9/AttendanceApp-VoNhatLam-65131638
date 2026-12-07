import { useEffect, useState } from 'react'
import { Alert, Button, Card, Input, Select, Table, Tag, Typography } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'
import { ApiError } from './api'
import { getEmployeeFilters, getEmployees } from './employees'
import type { Employee, EmployeeFilters, EmployeePage, EmployeeQuery, EmployeeSort } from './employees'

const defaultQuery: EmployeeQuery = {
  page: 1,
  pageSize: 20,
  keyword: '',
  sortBy: 'employeeCode',
  sortDirection: 'asc',
}

const statuses = [
  { value: 'active', label: 'Đang hoạt động' },
  { value: 'locked', label: 'Đã khóa' },
] as const

function loadError(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    if (error.status === 401) return 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
    if (error.status === 403) return 'Bạn không có quyền xem danh sách nhân viên.'
  }
  return fallback
}

function sortField(key: unknown): EmployeeSort {
  return key === 'fullName' || key === 'departmentName' ? key : 'employeeCode'
}

export default function EmployeesPage({ accessToken }: { accessToken: string }) {
  const [searchText, setSearchText] = useState('')
  const [query, setQuery] = useState<EmployeeQuery>(defaultQuery)
  const [reload, setReload] = useState(0)
  const [list, setList] = useState<{
    query: EmployeeQuery; token: string; reload: number; page?: EmployeePage; error?: string
  }>()
  const [options, setOptions] = useState<{
    token: string; reload: number; filters?: EmployeeFilters; error?: string
  }>()

  const loading = list?.query !== query || list.token !== accessToken || list.reload !== reload
  const listError = loading ? undefined : list.error
  const filterError = options?.token === accessToken && options.reload === reload ? options.error : undefined
  const result = list?.page
  const filters = options?.filters

  useEffect(() => {
    const timer = window.setTimeout(() => {
      const keyword = searchText.trim()
      setQuery((current) => current.keyword === keyword ? current : { ...current, keyword, page: 1 })
    }, 300)
    return () => window.clearTimeout(timer)
  }, [searchText])

  useEffect(() => {
    const controller = new AbortController()
    const { signal } = controller
    getEmployeeFilters(accessToken, signal)
      .then((options) => {
        if (!signal.aborted) setOptions({ token: accessToken, reload, filters: options })
      })
      .catch((error: unknown) => {
        if (!signal.aborted) setOptions({
          token: accessToken, reload, error: loadError(error, 'Không tải được phòng ban và vai trò.'),
        })
      })
    return () => controller.abort()
  }, [accessToken, reload])

  useEffect(() => {
    const controller = new AbortController()
    const { signal } = controller
    getEmployees(accessToken, query, signal)
      .then((page) => {
        if (!signal.aborted) setList({ query, token: accessToken, reload, page })
      })
      .catch((error: unknown) => {
        if (!signal.aborted) setList({
          query, token: accessToken, reload, error: loadError(error, 'Không tải được danh sách nhân viên.'),
        })
      })
    return () => controller.abort()
  }, [accessToken, query, reload])

  function changeFilters(next: Partial<EmployeeQuery>) {
    setQuery((current) => ({ ...current, ...next, page: 1 }))
  }

  function resetFilters() {
    setSearchText('')
    setQuery((current) => ({ ...current, page: 1, keyword: '', departmentId: undefined,
      roleCode: undefined, isLocked: undefined }))
  }

  const handleTableChange: NonNullable<TableProps<Employee>['onChange']> = (pagination, _filters, sorter, extra) => {
    if (extra.action === 'sort' && !Array.isArray(sorter)) {
      changeFilters({
        sortBy: sortField(sorter.columnKey),
        sortDirection: sorter.order === 'descend' ? 'desc' : 'asc',
      })
    } else if (extra.action === 'paginate') {
      const pageSize = pagination.pageSize ?? defaultQuery.pageSize
      setQuery((current) => ({
        ...current,
        pageSize,
        page: current.pageSize === pageSize ? (pagination.current ?? 1) : 1,
      }))
    }
  }

  function sortOrder(key: EmployeeSort) {
    if (query.sortBy !== key) return null
    return query.sortDirection === 'asc' ? 'ascend' : 'descend'
  }

  const columns: TableColumnsType<Employee> = [
    { title: 'Mã NV', dataIndex: 'employeeCode', key: 'employeeCode', sorter: true,
      sortOrder: sortOrder('employeeCode'), width: 115 },
    { title: 'Họ và tên', dataIndex: 'fullName', key: 'fullName', sorter: true,
      sortOrder: sortOrder('fullName'), width: 200 },
    { title: 'Tên đăng nhập', dataIndex: 'username', width: 130 },
    { title: 'Phòng ban', dataIndex: 'departmentName', key: 'departmentName', sorter: true,
      sortOrder: sortOrder('departmentName'), width: 210, render: (name: string | null) => name ?? '—' },
    { title: 'Chức vụ', dataIndex: 'positionName', width: 140, render: (name: string | null) => name ?? '—' },
    { title: 'Vai trò', dataIndex: 'roleName', width: 165, render: (name: string | null) => name ?? '—' },
    { title: 'Trạng thái', dataIndex: 'isLocked', width: 145,
      render: (locked: boolean) => <Tag color={locked ? 'warning' : 'success'}>{locked ? 'Đã khóa' : 'Đang hoạt động'}</Tag> },
  ]

  return (
    <Card className="employees-card">
      <Typography.Title id="screen-title" level={1}>Nhân sự</Typography.Title>
      <div className="employee-filters">
        <label className="employee-search">
          Tìm nhân viên
          <Input value={searchText} onChange={(event) => setSearchText(event.target.value)}
            placeholder="Nhập mã hoặc họ tên" allowClear maxLength={150} />
        </label>
        <label>
          Phòng ban
          <Select aria-label="Phòng ban" value={query.departmentId} allowClear disabled={!filters}
            placeholder="Tất cả phòng ban" onChange={(departmentId) => changeFilters({ departmentId })}
            options={filters?.departments.map(({ id, name }) => ({ value: id, label: name }))} />
        </label>
        <label>
          Vai trò
          <Select aria-label="Vai trò" value={query.roleCode} allowClear disabled={!filters}
            placeholder="Tất cả vai trò" onChange={(roleCode) => changeFilters({ roleCode })}
            options={filters?.roles.map(({ code, name }) => ({ value: code, label: name }))} />
        </label>
        <label>
          Trạng thái
          <Select aria-label="Trạng thái" allowClear placeholder="Tất cả trạng thái"
            value={query.isLocked === undefined ? undefined : query.isLocked ? 'locked' : 'active'}
            onChange={(status) => changeFilters({ isLocked: status === undefined ? undefined : status === 'locked' })}
            options={[...statuses]} />
        </label>
        <Button onClick={resetFilters}>Xóa bộ lọc</Button>
      </div>
      {(listError || filterError) && (
        <Alert className="portal-alert" showIcon type="error" title={listError || filterError}
          action={<Button size="small" onClick={() => setReload((value) => value + 1)}>Thử lại</Button>} />
      )}
      <Table<Employee> rowKey="id" columns={columns} dataSource={result?.items ?? []}
        loading={loading} onChange={handleTableChange} scroll={{ x: 1105 }}
        sortDirections={['ascend', 'descend', 'ascend']}
        locale={{ emptyText: listError ? 'Chưa tải được dữ liệu' : loading ? 'Đang tải…' : 'Không tìm thấy nhân viên' }}
        pagination={{
          current: query.page,
          pageSize: query.pageSize,
          total: result?.total ?? 0,
          showSizeChanger: true,
          pageSizeOptions: [5, 10, 20, 50, 100],
          showTotal: (total) => `${total} nhân viên`,
        }} />
    </Card>
  )
}
