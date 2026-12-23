import { useEffect, useState } from 'react'
import { Alert, Button, Card, Descriptions, Input, Modal, Select, Space, Spin, Table, Tag, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import { auditError, getAuditDetail, listAuditLogs } from './auditLogs'
import type { AuditDetail, AuditPage, AuditQuery, AuditRow } from './auditLogs'

const actions: Record<string, { label: string; color: string }> = {
  CREATE: { label: 'Thêm', color: 'green' },
  UPDATE: { label: 'Cập nhật', color: 'blue' },
  DELETE: { label: 'Xóa', color: 'red' },
  APPROVE: { label: 'Duyệt', color: 'green' },
  REJECT: { label: 'Từ chối', color: 'red' },
  CANCEL: { label: 'Hủy', color: 'orange' },
  LOCK: { label: 'Khóa tài khoản', color: 'red' },
  UNLOCK: { label: 'Mở khóa tài khoản', color: 'green' },
  RESET_PASSWORD: { label: 'Đặt lại mật khẩu', color: 'purple' },
  PASSWORD_RESET: { label: 'Đặt lại mật khẩu', color: 'purple' },
  CHANGE_PASSWORD: { label: 'Đổi mật khẩu', color: 'purple' },
}

const tables: Record<string, string> = {
  employees: 'Nhân sự', departments: 'Phòng ban', positions: 'Chức vụ',
  request_types: 'Loại đơn', shifts: 'Ca làm việc', work_locations: 'Điểm chấm công',
  roles: 'Vai trò', shift_assignments: 'Phân ca', requests: 'Đơn từ', attendance_logs: 'Chấm công',
}

const fields: Record<string, string> = {
  employee_code: 'Mã nhân viên', full_name: 'Họ tên', department_id: 'ID phòng ban',
  position_id: 'ID chức vụ', role_id: 'ID vai trò', is_locked: 'Khóa tài khoản',
  department_code: 'Mã phòng ban', department_name: 'Tên phòng ban',
  position_code: 'Mã chức vụ', position_name: 'Tên chức vụ',
  type_code: 'Mã loại đơn', type_name: 'Tên loại đơn', deduct_leave: 'Trừ phép',
  shift_code: 'Mã ca', shift_name: 'Tên ca', start_time: 'Giờ bắt đầu', end_time: 'Giờ kết thúc',
  late_grace_min: 'Ngưỡng đi trễ (phút)', early_leave_grace_min: 'Ngưỡng về sớm (phút)',
  location_name: 'Tên điểm', address: 'Địa chỉ', latitude: 'Vĩ độ', longitude: 'Kinh độ', radius_m: 'Bán kính (m)',
  employee_id: 'ID nhân viên', shift_id: 'ID ca', work_location_id: 'ID địa điểm', work_date: 'Ngày làm',
  request_code: 'Mã đơn', request_type_id: 'ID loại đơn', shift_assignment_id: 'ID phân ca',
  from_date: 'Từ ngày', to_date: 'Đến ngày', leave_days: 'Số ngày phép', status: 'Trạng thái',
  approver_employee_id: 'ID người xử lý', approved_date: 'Thời điểm duyệt',
}

const initialQuery: AuditQuery = { page: 1, pageSize: 20 }
const filterFieldStyle = { display: 'grid', gap: 6, minWidth: 0 }
type Filters = Pick<AuditQuery, 'keyword' | 'action' | 'tableName' | 'recordId' | 'from' | 'to'>
type Scalar = string | number | boolean | null | undefined
type Change = { key: string; before: Scalar; after: Scalar; changed: boolean }

const dateTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', dateStyle: 'short', timeStyle: 'medium',
})
const formatTime = (value: string) => dateTime.format(new Date(value))
const actor = (row: AuditRow) => row.actorName
  ? [row.actorCode, row.actorName].filter(Boolean).join(' · ')
  : row.actorEmployeeId ? `Nhân viên #${row.actorEmployeeId}` : 'Hệ thống'
const tableName = (name: string) => tables[name] ?? name
const renderAction = (action: string) => <Tag color={actions[action]?.color}>{actions[action]?.label ?? action}</Tag>
function valueLabel(value: Scalar) {
  if (value === undefined) return '—'
  if (value === null) return '(trống)'
  if (typeof value === 'boolean') return value ? 'Có' : 'Không'
  return String(value)
}

function changes(detail: AuditDetail): Change[] {
  const keys = new Set([...Object.keys(detail.before ?? {}), ...Object.keys(detail.after ?? {})])
  return [...keys].map((key) => {
    const before = detail.before?.[key]
    const after = detail.after?.[key]
    return { key, before, after, changed: before !== after }
  }).sort((a, b) => Number(b.changed) - Number(a.changed))
}

export default function AuditLogsPage({ accessToken }: { accessToken: string }) {
  const [draft, setDraft] = useState<Filters>({})
  const [query, setQuery] = useState<AuditQuery>(initialQuery)
  const [filterError, setFilterError] = useState('')
  const [result, setResult] = useState<{ query: AuditQuery; token: string; data?: AuditPage; error?: string }>()
  const [selected, setSelected] = useState<AuditRow>()
  const [details, setDetails] = useState<{ row: AuditRow; token: string; data?: AuditDetail; error?: string }>()
  const current = result?.query === query && result.token === accessToken ? result : undefined
  const detail = selected && details?.row === selected && details.token === accessToken ? details : undefined

  useEffect(() => {
    const controller = new AbortController()
    listAuditLogs(accessToken, query, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setResult({ query, token: accessToken, data })
      })
      .catch((error: unknown) => {
        if (!controller.signal.aborted) setResult({ query, token: accessToken, error: auditError(error) })
      })
    return () => controller.abort()
  }, [accessToken, query])

  useEffect(() => {
    if (!selected) return
    const controller = new AbortController()
    getAuditDetail(accessToken, selected.id, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setDetails({ row: selected, token: accessToken, data })
      })
      .catch((error: unknown) => {
        if (!controller.signal.aborted) setDetails({ row: selected, token: accessToken, error: auditError(error) })
      })
    return () => controller.abort()
  }, [accessToken, selected])

  function applyFilters() {
    if (draft.from && draft.to && draft.from > draft.to) {
      setFilterError('Ngày bắt đầu phải trước hoặc bằng ngày kết thúc.')
      return
    }
    if (draft.recordId && !/^[1-9]\d*$/.test(draft.recordId)) {
      setFilterError('ID bản ghi phải là số nguyên dương.')
      return
    }
    setFilterError('')
    setSelected(undefined)
    setQuery((previous) => ({ ...draft, keyword: draft.keyword?.trim(), page: 1, pageSize: previous.pageSize }))
  }

  const columns: TableColumnsType<AuditRow> = [
    { title: 'Thời gian', dataIndex: 'actionUtc', render: (value: string) => formatTime(value), width: 175 },
    { title: 'Người thực hiện', key: 'actor', render: (_, row) => actor(row) },
    { title: 'Hành động', dataIndex: 'action', render: renderAction, width: 155 },
    { title: 'Đối tượng', key: 'object', render: (_, row) => tableName(row.tableName) },
    { title: 'ID bản ghi', dataIndex: 'recordId', render: (value: number | null) => value ?? '—', width: 115 },
    { title: 'Thao tác', key: 'details', render: (_, row) => <Button onClick={() => setSelected(row)}>Xem chi tiết</Button>, width: 145 },
  ]
  const changeColumns: TableColumnsType<Change> = [
    { title: 'Trường dữ liệu', dataIndex: 'key', render: (key: string) => fields[key] ?? key, width: '30%' },
    { title: 'Trước', dataIndex: 'before', render: (value: Scalar, row) => <Typography.Text type={row.changed ? 'danger' : 'secondary'} style={{ overflowWrap: 'anywhere' }}>{valueLabel(value)}</Typography.Text> },
    { title: 'Sau', dataIndex: 'after', render: (value: Scalar, row) => <Typography.Text type={row.changed ? 'success' : 'secondary'} style={{ overflowWrap: 'anywhere' }}>{valueLabel(value)}</Typography.Text> },
    { title: 'Thay đổi', key: 'changed', render: (_, row) => row.changed ? <Tag color="blue">Có</Tag> : '—', width: 100 },
  ]

  return <div className="attendance-page">
    <Typography.Title id="screen-title" level={2}>Nhật ký hệ thống</Typography.Title>
    <Card>
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(100%, 180px), 1fr))', gap: 12, alignItems: 'end' }}>
        <label style={filterFieldStyle}>Người thực hiện
          <Input size="large" aria-label="Người thực hiện" placeholder="Mã hoặc tên nhân viên" allowClear maxLength={150}
            value={draft.keyword ?? ''} onChange={(e) => setDraft((old) => ({ ...old, keyword: e.target.value }))} onPressEnter={applyFilters} />
        </label>
        <label style={filterFieldStyle}>Hành động
          <Select size="large" aria-label="Hành động" allowClear placeholder="Tất cả" style={{ width: '100%' }}
            value={draft.action} onChange={(action: string | undefined) => setDraft((old) => ({ ...old, action }))}
            options={Object.entries(actions).map(([value, info]) => ({ value, label: info.label + ' · ' + value }))} />
        </label>
        <label style={filterFieldStyle}>Đối tượng
          <Select size="large" aria-label="Đối tượng" allowClear placeholder="Tất cả" style={{ width: '100%' }}
            value={draft.tableName} onChange={(tableName: string | undefined) => setDraft((old) => ({ ...old, tableName }))}
            options={Object.entries(tables).map(([value, label]) => ({ value, label }))} />
        </label>
        <label style={filterFieldStyle}>ID bản ghi
          <Input size="large" aria-label="ID bản ghi" placeholder="VD: 17" allowClear inputMode="numeric" style={{ width: '100%' }}
            value={draft.recordId ?? ''} maxLength={19} onChange={(e) => setDraft((old) => ({ ...old, recordId: e.target.value }))} onPressEnter={applyFilters} />
        </label>
        <label style={filterFieldStyle}>Từ ngày
          <Input size="large" aria-label="Từ ngày" type="date" style={{ width: '100%' }} value={draft.from ?? ''}
            onChange={(e) => setDraft((old) => ({ ...old, from: e.target.value }))} />
        </label>
        <label style={filterFieldStyle}>Đến ngày
          <Input size="large" aria-label="Đến ngày" type="date" style={{ width: '100%' }} value={draft.to ?? ''}
            onChange={(e) => setDraft((old) => ({ ...old, to: e.target.value }))} />
        </label>
      </div>
      <Space wrap style={{ marginTop: 16 }}>
        <Button type="primary" onClick={applyFilters}>Tìm kiếm</Button>
        <Button onClick={() => { setDraft({}); setFilterError(''); setSelected(undefined); setQuery({ ...initialQuery }) }}>Xóa bộ lọc</Button>
        <Button onClick={() => setQuery((old) => ({ ...old }))}>Tải lại</Button>
      </Space>
      {filterError && <Alert style={{ marginTop: 12 }} type="warning" showIcon title={filterError} />}
    </Card>
    {current?.error && <Alert type="error" showIcon title={current.error} />}
    <Table rowKey="id" columns={columns} dataSource={current?.data?.items ?? []} loading={!current}
      scroll={{ x: 900 }} locale={{ emptyText: 'Không có nhật ký phù hợp.' }}
      pagination={{ current: query.page, pageSize: query.pageSize, total: current?.data?.total ?? 0,
        showSizeChanger: true, pageSizeOptions: [10, 20, 50, 100], showTotal: (total) => `${total} bản ghi`,
        onChange: (page, pageSize) => setQuery((old) => ({ ...old, page, pageSize })) }} />
    <Modal open={Boolean(selected)} title={selected ? `Chi tiết nhật ký #${selected.id}` : 'Chi tiết nhật ký'}
      width={950} onCancel={() => { setSelected(undefined); setDetails(undefined) }}
      footer={<Button onClick={() => { setSelected(undefined); setDetails(undefined) }}>Đóng</Button>}>
      {selected && <>
        <Descriptions column={2} items={[
          { key: 'actor', label: 'Người thực hiện', children: actor(selected) },
          { key: 'time', label: 'Thời gian', children: formatTime(selected.actionUtc) },
          { key: 'action', label: 'Hành động', children: renderAction(selected.action) },
          { key: 'object', label: 'Đối tượng', children: tableName(selected.tableName) },
          { key: 'record', label: 'ID bản ghi', children: selected.recordId ?? '—' },
          { key: 'ip', label: 'IP kết nối', children: selected.ipAddress ?? '—' },
        ]} />
        <Typography.Title level={5}>Dữ liệu trước và sau</Typography.Title>
        {!detail && <Spin />}
        {detail?.error && <Alert type="error" showIcon title={detail.error}
          action={<Button onClick={() => setSelected({ ...selected })}>Thử lại</Button>} />}
        {detail?.data && <Table size="small" rowKey="key" pagination={false} columns={changeColumns}
          dataSource={changes(detail.data)} locale={{ emptyText: 'Nhật ký không có dữ liệu trước/sau được phép hiển thị.' }} />}
      </>}
    </Modal>
  </div>
}
