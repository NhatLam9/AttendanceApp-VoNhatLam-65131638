import { useEffect, useState } from 'react'
import { Alert, Button, Card, Dropdown, Input, Space, Table, Tag, Typography } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'
import CatalogEntryDialog from './CatalogEntryDialog'
import type { CatalogAction } from './CatalogEntryDialog'
import { catalogEntryLabel, catalogError, employeeCatalogs, getCatalog } from './catalog'
import type { CatalogEntry, CatalogKind, CatalogQuery, CatalogResult } from './catalog'

const initialQuery: CatalogQuery = { page: 1, pageSize: 20, keyword: '' }
const catalogKinds: CatalogKind[] = ['departments', 'positions', 'request-types']
const configurationKinds: CatalogKind[] = ['shifts', 'work-locations']

export default function CatalogPage({ accessToken, configuration }: { accessToken: string; configuration: boolean }) {
  const kinds = configuration ? configurationKinds : catalogKinds
  const [kind, setKind] = useState<CatalogKind>(kinds[0])

  return (
    <>
      <nav className="catalog-nav" aria-label={configuration ? 'Cấu hình chấm công' : 'Danh mục nhân sự'}>
        {kinds.map((item) => (
          <Button key={item} type={kind === item ? 'primary' : 'text'}
            aria-current={kind === item ? 'page' : undefined}
            onClick={() => setKind(item)}>{employeeCatalogs[item].label}</Button>
        ))}
      </nav>
      <CatalogTable key={kind} kind={kind} accessToken={accessToken} />
    </>
  )
}

function CatalogTable({ kind, accessToken }: { kind: CatalogKind; accessToken: string }) {
  const { label, noun } = employeeCatalogs[kind]
  const isLocation = kind === 'work-locations'
  const columns: TableColumnsType<CatalogEntry> = []
  if (!isLocation) columns.push({ title: `Mã ${noun}`, dataIndex: 'code', width: 140 })
  columns.push({ title: `Tên ${noun}`, dataIndex: 'name' })
  if (kind === 'request-types') {
    columns.push(
      { title: 'Trừ quỹ phép', dataIndex: 'deductLeave', width: 140,
        render: (deductLeave: boolean) => <Tag color={deductLeave ? 'blue' : 'default'}>{deductLeave ? 'Có' : 'Không'}</Tag> },
      { title: 'Số đơn', dataIndex: 'requestCount', align: 'right', width: 95 },
    )
  } else if (kind === 'shifts') {
    columns.push(
      { title: 'Bắt đầu', dataIndex: 'startTime', width: 105 },
      { title: 'Kết thúc', dataIndex: 'endTime', width: 105 },
      { title: 'Đi muộn (phút)', dataIndex: 'lateGraceMin', align: 'right', width: 140 },
      { title: 'Về sớm (phút)', dataIndex: 'earlyLeaveGraceMin', align: 'right', width: 140 },
      { title: 'Lượt phân ca', dataIndex: 'assignmentCount', align: 'right', width: 125 },
    )
  } else if (isLocation) {
    columns.push(
      { title: 'Địa chỉ', dataIndex: 'address' },
      { title: 'Tọa độ (vĩ độ, kinh độ)', key: 'coordinates', width: 200,
        render: (_, row) => `${row.latitude}, ${row.longitude}` },
      { title: 'Bán kính (m)', dataIndex: 'radiusM', align: 'right', width: 125 },
      { title: 'Lượt phân ca', dataIndex: 'assignmentCount', align: 'right', width: 125 },
    )
  } else {
    columns.push({ title: 'Số nhân viên', dataIndex: 'employeeCount', align: 'right', width: 130 })
  }

  const [query, setQuery] = useState(initialQuery)
  const [searchText, setSearchText] = useState('')
  const [reload, setReload] = useState(0)
  const [selected, setSelected] = useState<{ id: number; query: CatalogQuery }>()
  const [action, setAction] = useState<CatalogAction>()
  const [notice, setNotice] = useState('')
  const [result, setResult] = useState<{
    query: CatalogQuery; token: string; reload: number; data?: CatalogResult; error?: string
  }>()

  const loading = searchText.trim() !== query.keyword ||
    result?.query !== query || result.token !== accessToken || result.reload !== reload
  const error = loading ? undefined : result?.error
  const data = result?.data
  const entry = selected?.query === query ? data?.items.find(({ id }) => id === selected.id) : undefined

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
    getCatalog(kind, accessToken, query, signal)
      .then((data) => {
        if (!signal.aborted) setResult({ query, token: accessToken, reload, data })
      })
      .catch(async (error: unknown) => {
        const message = await catalogError(kind, error, `Không tải được danh sách ${employeeCatalogs[kind].noun}.`)
        if (!signal.aborted) setResult({ query, token: accessToken, reload, error: message })
      })
    return () => controller.abort()
  }, [kind, accessToken, query, reload])

  const handlePage: NonNullable<TableProps<CatalogEntry>['onChange']> = (pagination) => {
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
      setNotice(`Đã xóa ${noun} ${code}.`)
      if (query.page > 1 && data?.items.length === 1) {
        setQuery((current) => ({ ...current, page: current.page - 1 }))
      }
      setReload((value) => value + 1)
      return
    }
    setNotice(action.kind === 'create' ? `Đã thêm ${noun} ${code}.` : `Đã cập nhật ${noun} ${code}.`)
    setSearchText(code)
    setQuery((current) => ({ ...current, keyword: code, page: 1 }))
  }

  return (
    <Card>
      <div className="catalog-heading">
        <Typography.Title id="screen-title" level={1}>{label}</Typography.Title>
        <Space wrap size={[12, 8]}>
          <Typography.Text type="secondary" aria-live="polite">
            {entry ? catalogEntryLabel(entry) : `Chọn một ${noun} để thao tác`}
          </Typography.Text>
          <Dropdown trigger={['click']} disabled={!entry || loading} menu={{
            items: [
              { key: 'edit', label: `Sửa ${noun}` },
              { key: 'remove', label: `Xóa ${noun}`, danger: true },
            ],
            onClick: ({ key }) => {
              if (entry && !loading && (key === 'edit' || key === 'remove')) {
                setNotice('')
                setAction({ kind: key, entry })
              }
            },
          }}>
            <Button disabled={!entry || loading} aria-haspopup="menu">Thao tác</Button>
          </Dropdown>
          <Button type="primary" onClick={() => { setNotice(''); setAction({ kind: 'create' }) }}>{`Thêm ${noun}`}</Button>
        </Space>
      </div>
      <label className="catalog-search">
        {`Tìm ${noun}`}
        <Input value={searchText} onChange={(event) => setSearchText(event.target.value)}
          placeholder={isLocation ? 'Nhập tên hoặc địa chỉ' : `Nhập mã hoặc tên ${noun}`} allowClear maxLength={150} />
      </label>
      {notice && <Alert className="portal-alert" type="success" showIcon closable title={notice} onClose={() => setNotice('')} />}
      {error && <Alert className="portal-alert" type="error" showIcon title={error}
        action={<Button size="small" onClick={() => setReload((value) => value + 1)}>Thử lại</Button>} />}
      <Table<CatalogEntry> rowKey="id" columns={columns} dataSource={data?.items ?? []} loading={loading}
        scroll={{ x: kind === 'shifts' || isLocation ? 870 : kind === 'request-types' ? 620 : 520 }} onChange={handlePage}
        locale={{ emptyText: error ? 'Chưa tải được dữ liệu' : loading ? 'Đang tải…' : `Không tìm thấy ${noun}` }}
        rowSelection={{
          type: 'radio',
          selectedRowKeys: entry ? [entry.id] : [],
          getCheckboxProps: (row) => ({ disabled: loading, 'aria-label': `Chọn ${catalogEntryLabel(row)}` }),
          onSelect: (row) => setSelected({ id: row.id, query }),
        }}
        pagination={{
          current: query.page,
          pageSize: query.pageSize,
          total: data?.total ?? 0,
          pageSizeOptions: [5, 10, 20, 50, 100],
          showSizeChanger: true,
          showTotal: (total) => `${total} ${noun}`,
        }} />
      {action && <CatalogEntryDialog kind={kind} accessToken={accessToken} action={action}
        onCancel={() => setAction(undefined)} onSaved={saved} />}
    </Card>
  )
}
