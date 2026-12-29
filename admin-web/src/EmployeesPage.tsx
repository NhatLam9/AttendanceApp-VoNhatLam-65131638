import { roleDisplayName } from './roleDisplayName'
import { useEffect, useState } from 'react'
import type { ComponentPropsWithRef } from 'react'
import { Alert, Button, Card, Dropdown, Input, Select, Table, Tag, Typography } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'
import { ApiError } from './api'
import EmployeeActionModal from './EmployeeActionModal'
import type { EmployeeAction } from './EmployeeActionModal'
import EmployeeProfileModal from './EmployeeProfileModal'
import { employeeActionError, getEmployee, getEmployeeFilters, getEmployees } from './employees'
import type { Employee, EmployeeDetailFilters, EmployeeDetails, EmployeeFilters, EmployeePage, EmployeeQuery, EmployeeSort } from './employees'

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

type Props = {
  accessToken: string
  currentEmployeeId: string
  initialFilters?: EmployeeDetailFilters
  onSessionRevoked: () => void
}

const actionSuccess = {
  lock: 'Đã khóa tài khoản',
  unlock: 'Đã mở khóa tài khoản',
  password: 'Đã đặt lại mật khẩu cho',
  remove: 'Đã xóa nhân viên',
}

type EmployeeTableRowProps = ComponentPropsWithRef<'tr'> & {
  quickEdit?: {
    open: boolean
    onOpenChange: (open: boolean) => void
    onEdit: () => void
  }
}

function EmployeeTableRow({ quickEdit, ...rowProps }: EmployeeTableRowProps) {
  const row = <tr {...rowProps} />
  if (!quickEdit) return row

  return <Dropdown trigger={['contextMenu']} open={quickEdit.open} onOpenChange={quickEdit.onOpenChange}
    autoFocus menu={{
      items: [{ key: 'edit', label: 'Chỉnh sửa hồ sơ' }],
      onClick: quickEdit.onEdit,
    }}>
    {row}
  </Dropdown>
}

export default function EmployeesPage({ accessToken, currentEmployeeId, initialFilters, onSessionRevoked }: Props) {
  const [searchText, setSearchText] = useState('')
  const [query, setQuery] = useState<EmployeeQuery>(() => ({ ...defaultQuery, ...initialFilters }))
  const [reload, setReload] = useState(0)
  const [creating, setCreating] = useState(false)
  const [success, setSuccess] = useState('')
  const [editing, setEditing] = useState<EmployeeDetails>()
  const [loadingDetails, setLoadingDetails] = useState(false)
  const [detailsError, setDetailsError] = useState('')
  const [selection, setSelection] = useState<{ id: number; query: EmployeeQuery }>()
  const [quickEditRow, setQuickEditRow] = useState<{ id: number; query: EmployeeQuery }>()
  const [pendingAction, setPendingAction] = useState<{ employee: Employee; action: EmployeeAction }>()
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
  const selected = selection?.query === query
    ? result?.items.find(({ id }) => id === selection.id)
    : undefined
  const ownAccount = selected !== undefined && String(selected.id) === currentEmployeeId
  const lockAction = selected?.isLocked ? 'unlock' : 'lock'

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
      positionId: undefined, roleCode: undefined, isLocked: undefined }))
  }

  function handleCreated(employeeCode: string) {
    setCreating(false)
    setSuccess(`Đã thêm nhân viên ${employeeCode}.`)
    setSearchText(employeeCode)
    setQuery((current) => ({
      ...defaultQuery,
      pageSize: current.pageSize,
      sortBy: current.sortBy,
      sortDirection: current.sortDirection,
      keyword: employeeCode,
    }))
  }

  async function startEdit(employee: Employee) {
    setLoadingDetails(true)
    setDetailsError('')
    try {
      setEditing(await getEmployee(accessToken, employee.id))
    } catch (error) {
      setDetailsError(await employeeActionError(error, 'Không tải được hồ sơ nhân viên.'))
    } finally {
      setLoadingDetails(false)
    }
  }

  function handleEdited(employeeCode: string) {
    setEditing(undefined)
    setSuccess(`Đã cập nhật hồ sơ ${employeeCode}.`)
    setReload((value) => value + 1)
  }

  function handleActionSaved(employee: Employee, action: EmployeeAction) {
    setPendingAction(undefined)
    if (action === 'password' && String(employee.id) === currentEmployeeId) {
      onSessionRevoked()
      return
    }
    setSuccess(`${actionSuccess[action]} ${employee.employeeCode}.`)
    if (action === 'remove') {
      setSelection(undefined)
      if (query.page > 1 && result?.items.length === 1) {
        setQuery((current) => ({ ...current, page: current.page - 1 }))
      }
    }
    setReload((value) => value + 1)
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
      sortOrder: sortOrder('fullName'), width: 200,
      render: (name: string, employee) => <Button type="link" className="employee-name-link"
        disabled={loading || loadingDetails} aria-pressed={selected?.id === employee.id} onClick={() =>
          setSelection((current) => current?.id === employee.id && current.query === query ? undefined : { id: employee.id, query })}>
        {name}
      </Button> },
    { title: 'Tên đăng nhập', dataIndex: 'username', width: 130 },
    { title: 'Email', dataIndex: 'email', width: 230, ellipsis: true, render: (email: string | null) => email?.trim() || '—' },
    { title: 'Số điện thoại', dataIndex: 'phone', width: 140, render: (phone: string | null) => phone?.trim() || '—' },
    { title: 'Phòng ban', dataIndex: 'departmentName', key: 'departmentName', sorter: true,
      sortOrder: sortOrder('departmentName'), width: 210, render: (name: string | null) => name ?? '—' },
    { title: 'Chức vụ', dataIndex: 'positionName', width: 140, render: (name: string | null) => name ?? '—' },
    { title: 'Vai trò', dataIndex: 'roleName', width: 165, render: (name: string | null, row) => roleDisplayName(row.roleCode, name) },
    { title: 'Trạng thái', dataIndex: 'isLocked', width: 145, fixed: 'right',
      render: (locked: boolean) => <Tag color={locked ? 'warning' : 'success'}>{locked ? 'Đã khóa' : 'Đang hoạt động'}</Tag> },
  ]

  return (
    <Card className="employees-card">
      <div className="employees-heading">
        <Typography.Title id="screen-title" level={1}>Nhân viên & tài khoản</Typography.Title>
        <div className="employee-toolbar">
          <Typography.Text type="secondary" aria-live="polite">
            {selected ? `${selected.employeeCode} · ${selected.fullName}` : 'Chọn một nhân viên để thao tác'}
          </Typography.Text>
          <Dropdown trigger={['click']} disabled={!selected || loading || loadingDetails} menu={{
            items: [
              { key: 'edit', label: 'Sửa hồ sơ', disabled: !filters },
              { key: lockAction, label: selected?.isLocked ? 'Mở khóa tài khoản' : 'Khóa tài khoản', disabled: ownAccount },
              { key: 'password', label: 'Đặt lại mật khẩu' },
              { key: 'remove', label: 'Xóa nhân viên', danger: true, disabled: ownAccount },
            ],
            onClick: ({ key }) => {
              if (!selected || loading || loadingDetails) return
              setDetailsError('')
              if (key === 'edit') void startEdit(selected)
              else if (key === 'lock' || key === 'unlock' || key === 'password' || key === 'remove') {
                setPendingAction({ employee: selected, action: key })
              }
            },
          }}>
            <Button disabled={!selected || loading || loadingDetails} aria-haspopup="menu">Thao tác</Button>
          </Dropdown>
          <Button type="primary" disabled={!filters?.roles.length} onClick={() => setCreating(true)}>
            Thêm nhân viên
          </Button>
        </div>
      </div>
      {success && (
        <Alert className="portal-alert" type="success" showIcon closable title={success} onClose={() => setSuccess('')} />
      )}
      {creating && filters && (
        <EmployeeProfileModal accessToken={accessToken} filters={filters}
          onCancel={() => setCreating(false)} onSaved={handleCreated} />
      )}
      {editing && filters && (
        <EmployeeProfileModal accessToken={accessToken} filters={filters} employee={editing}
          ownAccount={String(editing.id) === currentEmployeeId}
          onCancel={() => setEditing(undefined)} onSaved={handleEdited} />
      )}
      {pendingAction && (
        <EmployeeActionModal accessToken={accessToken} employee={pendingAction.employee} action={pendingAction.action}
          onCancel={() => setPendingAction(undefined)}
          onSaved={() => handleActionSaved(pendingAction.employee, pendingAction.action)} />
      )}
      {detailsError && (
        <Alert className="portal-alert" type="error" showIcon title={detailsError} />
      )}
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
          Chức vụ
          <Select aria-label="Chức vụ" value={query.positionId} allowClear disabled={!filters}
            placeholder="Tất cả chức vụ" onChange={(positionId) => changeFilters({ positionId })}
            options={filters?.positions.map(({ id, name }) => ({ value: id, label: name }))} />
        </label>
        <label>
          Vai trò
          <Select aria-label="Vai trò" value={query.roleCode} allowClear disabled={!filters}
            placeholder="Tất cả vai trò" onChange={(roleCode) => changeFilters({ roleCode })}
            options={filters?.roles.map(({ code, name }) => ({ value: code, label: roleDisplayName(code, name) }))} />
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
      <Table<Employee> rowKey="id" dataSource={result?.items ?? []}
        loading={loading || loadingDetails} onChange={handleTableChange} scroll={{ x: 1475 }}
        columns={columns}
        components={{ body: { row: EmployeeTableRow } }}
        onRow={(employee): EmployeeTableRowProps => {
          if (!filters || loading || loadingDetails) return {}

          return { quickEdit: {
            open: quickEditRow?.id === employee.id && quickEditRow.query === query,
            onOpenChange: (open) => {
              if (open) {
                const row = { id: employee.id, query }
                setSelection(row)
                setQuickEditRow(row)
              } else {
                setQuickEditRow((current) => current?.id === employee.id ? undefined : current)
              }
            },
            onEdit: () => {
              setQuickEditRow(undefined)
              void startEdit(employee)
            },
          } }
        }}
        rowClassName={(employee) => selected?.id === employee.id ? 'ant-table-row-selected' : ''}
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
