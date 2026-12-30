import { EyeOutlined } from '@ant-design/icons'
import { useEffect, useState } from 'react'
import { Alert, Button, Card, Dropdown, Input, Space, Table, Tag, Typography } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'
import CatalogEntryDialog from './CatalogEntryDialog'
import RequestTemplateDialog from './RequestTemplateDialog'
import WorkLocationQrDialog from './WorkLocationQrDialog'
import type { CatalogAction } from './CatalogEntryDialog'
import { catalogEntryLabel, catalogError, employeeCatalogs, getCatalog, notifyQrAttendance } from './catalog'
import type { CatalogDetailKind, CatalogEntry, CatalogKind, CatalogQuery, CatalogResult } from './catalog'
import { catalogKinds, configurationKinds } from './adminRoute'
import type { CatalogRoute } from './adminRoute'
import { selectableTableRows } from './selectableTableRows'

const initialQuery: CatalogQuery = { page: 1, pageSize: 20, keyword: '' }
type OnDetails = (kind: CatalogDetailKind, id: number) => void

export default function CatalogPage({ accessToken, route, onNavigate, onDetails }: {
  accessToken: string
  route: CatalogRoute
  onNavigate: (route: CatalogRoute) => void
  onDetails: OnDetails
}) {
  const { section, kind } = route
  const configuration = section === 'configuration'

  function renderTab(target: CatalogRoute) {
    const selected = kind === target.kind
    return <Button key={target.kind} type={selected ? 'primary' : 'text'}
      aria-current={selected ? 'page' : undefined}
      onClick={() => onNavigate(target)}>{employeeCatalogs[target.kind].label}</Button>
  }

  return (
    <>
      <nav className="catalog-nav" aria-label={configuration ? 'Cấu hình chấm công' : 'Danh mục nhân sự'}>
        {configuration
          ? configurationKinds.map((item) => renderTab({ section, kind: item }))
          : catalogKinds.map((item) => renderTab({ section, kind: item }))}
      </nav>
      <CatalogTable key={kind} kind={kind} accessToken={accessToken} onDetails={onDetails} />
    </>
  )
}

function CatalogTable({ kind, accessToken, onDetails }: {
  kind: CatalogKind; accessToken: string; onDetails: OnDetails
}) {
  const { label, noun } = employeeCatalogs[kind]
  const isLocation = kind === 'work-locations'
  const [qrLocation, setQrLocation] = useState<{
    entry: CatalogEntry; noticeRequest: ReturnType<typeof notifyQrAttendance>
  }>()
  const [template, setTemplate] = useState<CatalogEntry>()
  function openDetails(row: CatalogEntry) {
    if (kind === 'request-types') setTemplate(row)
    else onDetails(kind, row.id)
  }

  function detailCount(count: number | undefined, row: CatalogEntry) {
    return <Button type="link" size="small" aria-label={`Xem chi tiết ${catalogEntryLabel(row)}`}
      onClick={(event) => { event.stopPropagation(); openDetails(row) }}>{count ?? 0}</Button>
  }

  const columns: TableColumnsType<CatalogEntry> = []
  if (!isLocation) columns.push({ title: `Mã ${noun}`, dataIndex: 'code', width: 140 })
  columns.push({ title: `Tên ${noun}`, dataIndex: 'name' })
  if (kind === 'request-types') {
    columns.push(
      { title: 'Trừ quỹ phép', dataIndex: 'deductLeave', width: 140,
        render: (deductLeave: boolean) => <Tag color={deductLeave ? 'blue' : 'default'}>{deductLeave ? 'Có' : 'Không'}</Tag> },
      { title: 'Số đơn', dataIndex: 'requestCount', align: 'right', width: 95 },
      { title: 'Mẫu đơn', key: 'template', align: 'center', width: 104, render: (_, row) =>
        <Button type="text" icon={<EyeOutlined />} title="Xem mẫu đơn"
          aria-label={`Xem mẫu đơn ${catalogEntryLabel(row)}`}
          onClick={(event) => { event.stopPropagation(); openDetails(row) }} /> },
    )
  } else if (kind === 'shifts') {
    columns.push(
      { title: 'Bắt đầu', dataIndex: 'startTime', width: 105 },
      { title: 'Kết thúc', dataIndex: 'endTime', width: 105 },
      { title: 'Đi muộn (phút)', dataIndex: 'lateGraceMin', align: 'right', width: 140 },
      { title: 'Về sớm (phút)', dataIndex: 'earlyLeaveGraceMin', align: 'right', width: 140 },
      { title: 'Lượt phân ca', dataIndex: 'assignmentCount', align: 'right', width: 125, render: detailCount },
    )
  } else if (isLocation) {
    columns.push(
      { title: 'Địa chỉ', dataIndex: 'address' },
      { title: 'Tọa độ (vĩ độ, kinh độ)', key: 'coordinates', width: 200,
        render: (_, row) => `${row.latitude}, ${row.longitude}` },
      { title: 'Bán kính (m)', dataIndex: 'radiusM', align: 'right', width: 125 },
      { title: 'Lượt phân ca', dataIndex: 'assignmentCount', align: 'right', width: 125, render: detailCount },
    )
  } else {
    columns.push({ title: 'Số nhân viên', dataIndex: 'employeeCount', align: 'right', width: 130, render: detailCount })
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
              { key: 'details', label: kind === 'request-types' ? 'Xem mẫu đơn' : 'Xem chi tiết' },
              ...(isLocation ? [{ key: 'qr', label: 'Phát QR chấm công' }] : []),
              { key: 'edit', label: `Sửa ${noun}` },
              { key: 'remove', label: `Xóa ${noun}`, danger: true },
            ],
            onClick: ({ key }) => {
              if (!entry || loading) return
              if (key === 'details') {
                openDetails(entry)
              } else if (key === 'qr') {
                setQrLocation({ entry, noticeRequest: notifyQrAttendance(entry.id, accessToken) })
              } else if (key === 'edit' || key === 'remove') {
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
      <Table<CatalogEntry> rowKey="id" dataSource={data?.items ?? []} loading={loading}
        scroll={{ x: kind === 'shifts' || isLocation ? 870 : kind === 'request-types' ? 620 : 520 }} onChange={handlePage}
        locale={{ emptyText: error ? 'Chưa tải được dữ liệu' : loading ? 'Đang tải…' : `Không tìm thấy ${noun}` }}
        {...selectableTableRows({
          columns, selectedId: entry?.id, disabled: loading, rowLabel: catalogEntryLabel,
          onToggle: ({ id }) => setSelected((current) =>
            current?.id === id && current.query === query ? undefined : { id, query }),
        })}
        pagination={{
          current: query.page,
          pageSize: query.pageSize,
          total: data?.total ?? 0,
          pageSizeOptions: [5, 10, 20, 50, 100],
          showSizeChanger: true,
          showTotal: (total) => `${total} ${noun}`,
        }} />
      {qrLocation && <WorkLocationQrDialog id={qrLocation.entry.id} name={qrLocation.entry.name} token={accessToken}
        noticeRequest={qrLocation.noticeRequest}
        onClose={() => setQrLocation(undefined)} />}
      {template && <RequestTemplateDialog key={template.id} entry={template} accessToken={accessToken} onClose={() => setTemplate(undefined)} />}
      {action && <CatalogEntryDialog kind={kind} accessToken={accessToken} action={action}
        onCancel={() => setAction(undefined)} onSaved={saved} />}
    </Card>
  )
}
