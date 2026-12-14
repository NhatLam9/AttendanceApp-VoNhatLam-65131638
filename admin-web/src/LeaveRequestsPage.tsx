import { useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, Descriptions, Form, Input, Modal, Select, Space, Table, Tag, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import { ApiError } from './api'
import { leaveError, leaveStatuses, listLeaveRequests, reviewLeaveRequest } from './leaveRequests'
import type { LeaveQuery, LeaveRequest } from './leaveRequests'

const formatDate = (value: string) => value.split('-').reverse().join('/')
const formatDays = new Intl.NumberFormat('vi-VN')

function period(row: LeaveRequest) {
  const start = formatDate(row.fromDate)
  return row.fromDate === row.toDate ? start : `${start} – ${formatDate(row.toDate)}`
}

function statusTag(status: LeaveRequest['status']) {
  const { color, label } = leaveStatuses[status]
  return <Tag color={color}>{label}</Tag>
}

export default function LeaveRequestsPage({ accessToken }: { accessToken: string }) {
  const [query, setQuery] = useState<LeaveQuery>({ page: 1, pageSize: 20, status: 'Pending' })
  const [result, setResult] = useState<{
    query: LeaveQuery; accessToken: string; rows: LeaveRequest[]; total: number; error?: string
  }>()
  const [selected, setSelected] = useState<LeaveRequest>()
  const [rejecting, setRejecting] = useState(false)
  const [processing, setProcessing] = useState(false)
  const [dialogError, setDialogError] = useState('')
  const [notice, setNotice] = useState('')
  const [form] = Form.useForm<{ reason: string }>()
  const inFlight = useRef(false)

  const current = result?.query === query && result.accessToken === accessToken ? result : undefined

  useEffect(() => {
    const controller = new AbortController()
    listLeaveRequests(accessToken, query, controller.signal)
      .then((page) => {
        if (controller.signal.aborted) return
        const lastPage = Math.max(1, Math.ceil(page.total / query.pageSize))
        if (query.page > lastPage) {
          setQuery({ ...query, page: lastPage })
          return
        }
        setResult({ query, accessToken, rows: page.items, total: page.total })
      })
      .catch(async (failure: unknown) => {
        if (controller.signal.aborted) return
        const error = await leaveError(failure, 'Không tải được danh sách đơn nghỉ phép.')
        if (!controller.signal.aborted) setResult({ query, accessToken, rows: [], total: 0, error })
      })
    return () => controller.abort()
  }, [accessToken, query])

  function reload() {
    setQuery((previous) => ({ ...previous }))
  }

  function open(row: LeaveRequest) {
    setDialogError('')
    setRejecting(false)
    setSelected(row)
  }

  async function submit(reason?: string) {
    if (!selected || inFlight.current) return
    inFlight.current = true
    setProcessing(true)
    setDialogError('')
    setNotice('')
    try {
      await reviewLeaveRequest(accessToken, selected.id, reason)
      setNotice(reason === undefined ? `Đã duyệt đơn ${selected.requestCode}.` : `Đã từ chối đơn ${selected.requestCode}.`)
      setSelected(undefined)
      reload()
    } catch (failure: unknown) {
      setDialogError(await leaveError(failure, 'Chưa xác nhận được kết quả. Hãy tải lại danh sách để kiểm tra.'))
      if (failure instanceof ApiError && (failure.status === 409 || failure.status === 404)) reload()
    } finally {
      inFlight.current = false
      setProcessing(false)
    }
  }

  const columns: TableColumnsType<LeaveRequest> = [
    { title: 'Mã đơn', dataIndex: 'requestCode' },
    { title: 'Nhân viên', key: 'employee', render: (_, row) => `${row.employeeCode} · ${row.employeeName}` },
    { title: 'Phòng ban', dataIndex: 'departmentName', render: (name) => name ?? '—' },
    { title: 'Thời gian nghỉ', key: 'period', render: (_, row) => period(row) },
    { title: 'Số ngày', dataIndex: 'leaveDays', render: (days) => formatDays.format(days) },
    { title: 'Trạng thái', dataIndex: 'status', render: statusTag },
    { title: 'Thao tác', key: 'action', render: (_, row) => <Button onClick={() => open(row)}>
      {row.status === 'Pending' ? 'Xem và xử lý' : 'Xem chi tiết'}
    </Button> },
  ]

  return <div className="attendance-page">
    <Typography.Title id="screen-title" level={2}>Đơn nghỉ phép</Typography.Title>
    <Card>
      <Space wrap>
        <Input.Search aria-label="Tìm đơn nghỉ phép" placeholder="Mã đơn, mã hoặc tên nhân viên" maxLength={150}
          allowClear onSearch={(keyword) => setQuery((previous) => ({ ...previous, keyword: keyword.trim(), page: 1 }))} />
        <Select aria-label="Lọc trạng thái đơn" style={{ minWidth: 150 }} value={query.status ?? 'all'}
          options={[
            { value: 'all', label: 'Tất cả trạng thái' },
            ...Object.entries(leaveStatuses).map(([value, { label }]) => ({ value, label })),
          ]}
          onChange={(status: LeaveRequest['status'] | 'all') =>
            setQuery((previous) => ({ ...previous, status: status === 'all' ? undefined : status, page: 1 }))} />
        <Button onClick={reload}>Tải lại</Button>
      </Space>
    </Card>
    {notice && <Alert type="success" showIcon title={notice} role="status" closable onClose={() => setNotice('')} />}
    {current?.error ? <Alert type="error" showIcon title={current.error} role="alert" />
      : <Table rowKey="id" columns={columns} dataSource={current?.rows ?? []} loading={!current} scroll={{ x: 940 }}
          locale={{ emptyText: 'Chưa có đơn nghỉ phép theo bộ lọc.' }}
          pagination={{ current: query.page, pageSize: query.pageSize, total: current?.total ?? 0,
            onChange: (page, pageSize) => setQuery((previous) => ({ ...previous, page, pageSize })) }} />}
    <Modal open={Boolean(selected)} title={rejecting ? 'Từ chối đơn nghỉ phép' : 'Chi tiết đơn nghỉ phép'}
      destroyOnHidden closable={!processing} mask={{ closable: !processing }} keyboard={!processing}
      onCancel={() => { if (!inFlight.current) setSelected(undefined) }}
      footer={selected?.status === 'Pending'
        ? rejecting
          ? <Space>
              <Button disabled={processing} onClick={() => { setDialogError(''); setRejecting(false) }}>Quay lại</Button>
              <Button danger type="primary" loading={processing} onClick={form.submit}>Xác nhận từ chối</Button>
            </Space>
          : <Space>
              <Button danger disabled={processing} onClick={() => { setDialogError(''); setRejecting(true) }}>Từ chối</Button>
              <Button type="primary" loading={processing} onClick={() => { void submit() }}>Duyệt đơn</Button>
            </Space>
        : <Button onClick={() => setSelected(undefined)}>Đóng</Button>}
    >
      {selected && <Descriptions column={1} items={[
        { key: 'code', label: 'Mã đơn', children: selected.requestCode },
        { key: 'employee', label: 'Nhân viên', children: `${selected.employeeCode} · ${selected.employeeName}` },
        { key: 'period', label: 'Thời gian nghỉ', children: period(selected) },
        { key: 'days', label: 'Số ngày nghỉ', children: formatDays.format(selected.leaveDays) },
        { key: 'reason', label: 'Lý do xin nghỉ', children: selected.reason },
        { key: 'status', label: 'Trạng thái', children: statusTag(selected.status) },
        ...(selected.reviewerName ? [{ key: 'reviewer', label: 'Người xử lý', children: selected.reviewerName }] : []),
        ...(selected.rejectReason ? [{ key: 'rejectReason', label: 'Lý do từ chối', children: selected.rejectReason }] : []),
      ]} />}
      {rejecting && <Form form={form} layout="vertical" clearOnDestroy disabled={processing}
        onFinish={({ reason }) => { void submit(reason.trim()) }}>
        <Form.Item name="reason" label="Lý do từ chối"
          rules={[{ required: true, whitespace: true, max: 500, message: 'Nhập lý do từ chối, tối đa 500 ký tự.' }]}>
          <Input.TextArea rows={3} maxLength={500} showCount />
        </Form.Item>
      </Form>}
      {dialogError && <Alert type="error" showIcon title={dialogError} role="alert" />}
    </Modal>
  </div>
}
