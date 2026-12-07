import { useEffect, useState } from 'react'
import { Alert, Button, Card, Dropdown, Input, Space, Table, Typography } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'
import DepartmentDialog from './DepartmentDialog'
import type { DepartmentAction } from './DepartmentDialog'
import { departmentError, getDepartments } from './departments'
import type { Department, DepartmentPage, DepartmentQuery } from './departments'

const columns: TableColumnsType<Department> = [
  { title: 'Mã phòng ban', dataIndex: 'code', width: 140 },
  { title: 'Tên phòng ban', dataIndex: 'name' },
  { title: 'Số nhân viên', dataIndex: 'employeeCount', align: 'right', width: 130 },
]

const initialQuery: DepartmentQuery = { page: 1, pageSize: 20, keyword: '' }

export default function DepartmentsPage({ accessToken }: { accessToken: string }) {
  const [query, setQuery] = useState(initialQuery)
  const [searchText, setSearchText] = useState('')
  const [reload, setReload] = useState(0)
  const [selected, setSelected] = useState<{ id: number; query: DepartmentQuery }>()
  const [action, setAction] = useState<DepartmentAction>()
  const [notice, setNotice] = useState('')
  const [result, setResult] = useState<{
    query: DepartmentQuery; token: string; reload: number; data?: DepartmentPage; error?: string
  }>()

  const loading = result?.query !== query || result.token !== accessToken || result.reload !== reload
  const error = loading ? undefined : result?.error
  const data = result?.data
  const department = selected?.query === query ? data?.items.find(({ id }) => id === selected.id) : undefined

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
    getDepartments(accessToken, query, signal)
      .then((data) => {
        if (!signal.aborted) setResult({ query, token: accessToken, reload, data })
      })
      .catch(async (error: unknown) => {
        const message = await departmentError(error, 'Không tải được danh sách phòng ban.')
        if (!signal.aborted) setResult({ query, token: accessToken, reload, error: message })
      })
    return () => controller.abort()
  }, [accessToken, query, reload])

  const handlePage: NonNullable<TableProps<Department>['onChange']> = (pagination) => {
    const pageSize = pagination.pageSize ?? initialQuery.pageSize
    setQuery((current) => ({
      ...current, pageSize, page: pageSize === current.pageSize ? (pagination.current ?? 1) : 1,
    }))
  }

  function saved(code: string) {
    if (!action) return
    setAction(undefined)
    setSelected(undefined)
    if (action.kind === 'remove') {
      setNotice(`Đã xóa phòng ban ${code}.`)
      if (query.page > 1 && data?.items.length === 1) {
        setQuery((current) => ({ ...current, page: current.page - 1 }))
      }
      setReload((value) => value + 1)
      return
    }
    setNotice(action.kind === 'create' ? `Đã thêm phòng ban ${code}.` : `Đã cập nhật phòng ban ${code}.`)
    setSearchText(code)
    setQuery((current) => ({ ...current, keyword: code, page: 1 }))
  }

  return (
    <Card>
      <div className="departments-heading">
        <Typography.Title id="screen-title" level={1}>Phòng ban</Typography.Title>
        <Space wrap size={[12, 8]}>
          <Typography.Text type="secondary" aria-live="polite">
            {department ? `${department.code} · ${department.name}` : 'Chọn một phòng ban để thao tác'}
          </Typography.Text>
          <Dropdown trigger={['click']} disabled={!department || loading} menu={{
            items: [
              { key: 'edit', label: 'Sửa phòng ban' },
              { key: 'remove', label: 'Xóa phòng ban', danger: true },
            ],
            onClick: ({ key }) => {
              if (department && !loading && (key === 'edit' || key === 'remove')) {
                setNotice('')
                setAction({ kind: key, department })
              }
            },
          }}>
            <Button disabled={!department || loading} aria-haspopup="menu">Thao tác</Button>
          </Dropdown>
          <Button type="primary" onClick={() => { setNotice(''); setAction({ kind: 'create' }) }}>Thêm phòng ban</Button>
        </Space>
      </div>
      <label className="department-search">
        Tìm phòng ban
        <Input value={searchText} onChange={(event) => setSearchText(event.target.value)}
          placeholder="Nhập mã hoặc tên phòng ban" allowClear maxLength={150} />
      </label>
      {notice && <Alert className="portal-alert" type="success" showIcon closable title={notice} onClose={() => setNotice('')} />}
      {error && <Alert className="portal-alert" type="error" showIcon title={error}
        action={<Button size="small" onClick={() => setReload((value) => value + 1)}>Thử lại</Button>} />}
      <Table<Department> rowKey="id" columns={columns} dataSource={data?.items ?? []} loading={loading}
        scroll={{ x: 520 }} onChange={handlePage}
        locale={{ emptyText: error ? 'Chưa tải được dữ liệu' : loading ? 'Đang tải…' : 'Không tìm thấy phòng ban' }}
        rowSelection={{
          type: 'radio',
          selectedRowKeys: department ? [department.id] : [],
          getCheckboxProps: (row) => ({ disabled: loading, 'aria-label': `Chọn ${row.code} · ${row.name}` }),
          onSelect: (row) => setSelected({ id: row.id, query }),
        }}
        pagination={{
          current: query.page,
          pageSize: query.pageSize,
          total: data?.total ?? 0,
          pageSizeOptions: [5, 10, 20, 50, 100],
          showSizeChanger: true,
          showTotal: (total) => `${total} phòng ban`,
        }} />
      {action && <DepartmentDialog accessToken={accessToken} action={action}
        onCancel={() => setAction(undefined)} onSaved={saved} />}
    </Card>
  )
}
