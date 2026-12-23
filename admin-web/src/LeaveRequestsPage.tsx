import { useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, ConfigProvider, Descriptions, Form, Input, Modal, Select, Space, Table, Tag, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import { ApiError } from './api'
import { reviewError, requestStatuses, listReviewRequests, reviewRequest } from './leaveRequests'
import ExplanationEvidence from './ExplanationEvidence'
import { listAssignmentOptions } from './shiftAssignments'
import type { AssignmentOptions } from './shiftAssignments'
import type { LeaveRequest, ReviewKind, ReviewQuery, ReviewRequest } from './leaveRequests'

const formatDate = (value: string) => value.split('-').reverse().join('/')
const formatDays = new Intl.NumberFormat('vi-VN')
const clock = new Intl.DateTimeFormat('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
const vietnamTime = (value: string | null) => value ? clock.format(new Date(value)) : 'Chưa ghi nhận'

function period(row: LeaveRequest) {
  const start = formatDate(row.fromDate)
  return row.fromDate === row.toDate ? start : `${start} – ${formatDate(row.toDate)}`
}

function statusTag(status: LeaveRequest['status']) {
  const { color, label } = requestStatuses[status]
  return <Tag color={color}>{label}</Tag>
}

export default function LeaveRequestsPage({ accessToken, kind, canChooseDepartment }: {
  accessToken: string
  kind: ReviewKind
  canChooseDepartment: boolean
}) {
  const title = kind === 'leave' ? 'Đơn nghỉ phép' : 'Đơn giải trình'
  const noun = kind === 'leave' ? 'đơn nghỉ phép' : 'đơn giải trình'
  const [query, setQuery] = useState<ReviewQuery>({ page: 1, pageSize: 20, status: 'Pending' })
  const [keywordDraft, setKeywordDraft] = useState('')
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  const [filterError, setFilterError] = useState('')
  const [departmentAttempt, setDepartmentAttempt] = useState(0)
  const [departmentResult, setDepartmentResult] = useState<{
    accessToken: string; attempt: number; items?: AssignmentOptions['departments']; failed?: boolean
  }>()
  const [result, setResult] = useState<{
    query: ReviewQuery; accessToken: string; rows: ReviewRequest[]; total: number; error?: string
  }>()
  const [selected, setSelected] = useState<ReviewRequest>()
  const [rejecting, setRejecting] = useState(false)
  const [processing, setProcessing] = useState(false)
  const [dialogError, setDialogError] = useState('')
  const [notice, setNotice] = useState('')
  const [form] = Form.useForm<{ reason: string }>()
  const inFlight = useRef(false)

  const current = result?.query === query && result.accessToken === accessToken ? result : undefined
  const departments = departmentResult?.accessToken === accessToken && departmentResult.attempt === departmentAttempt
    ? departmentResult : undefined

  useEffect(() => {
    if (!canChooseDepartment) return
    const controller = new AbortController()
    listAssignmentOptions(accessToken, controller.signal)
      .then(({ departments }) => {
        if (!controller.signal.aborted) setDepartmentResult({ accessToken, attempt: departmentAttempt, items: departments })
      })
      .catch(() => {
        if (!controller.signal.aborted) setDepartmentResult({ accessToken, attempt: departmentAttempt, failed: true })
      })
    return () => controller.abort()
  }, [accessToken, canChooseDepartment, departmentAttempt])

  useEffect(() => {
    const controller = new AbortController()
    let fetching = false
    let blocked = false
    async function refresh(background = false) {
      if (controller.signal.aborted || fetching || blocked ||
          (background && (document.hidden || inFlight.current))) return
      fetching = true
      await listReviewRequests(kind, accessToken, query, controller.signal)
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
        const error = await reviewError(failure, `Không tải được danh sách ${noun}.`)
        if (controller.signal.aborted) return
        const denied = failure instanceof ApiError && (failure.status === 401 || failure.status === 403)
        if (denied) blocked = true
        setResult((previous) => {
          // Keep the last good table visible during temporary background failures.
          if (background && !denied && previous?.query === query &&
              previous.accessToken === accessToken && !previous.error) return previous
          return { query, accessToken, rows: [], total: 0, error }
        })
      })
      .finally(() => { fetching = false })
    }
    void refresh()
    const timer = window.setInterval(() => { void refresh(true) }, 3000)
    const resume = () => { if (!document.hidden) void refresh(true) }
    document.addEventListener('visibilitychange', resume)
    window.addEventListener('focus', resume)
    return () => {
      controller.abort()
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', resume)
      window.removeEventListener('focus', resume)
    }
  }, [accessToken, kind, noun, query])

  function applyDates() {
    if (from && to && from > to) {
      setFilterError('Ngày bắt đầu phải trước hoặc bằng ngày kết thúc.')
      return
    }
    setFilterError('')
    setQuery((previous) => ({ ...previous, from: from || undefined, to: to || undefined, page: 1 }))
  }

  function clearFilters() {
    setKeywordDraft('')
    setFrom('')
    setTo('')
    setFilterError('')
    setQuery(({ pageSize }) => ({ page: 1, pageSize }))
  }

  function reload() {
    setQuery((previous) => ({ ...previous }))
  }

  function open(row: ReviewRequest) {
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
      await reviewRequest(kind, accessToken, selected.id, reason)
      setNotice(reason === undefined ? `Đã duyệt đơn ${selected.requestCode}.` : `Đã từ chối đơn ${selected.requestCode}.`)
      setSelected(undefined)
      reload()
    } catch (failure: unknown) {
      setDialogError(await reviewError(failure, 'Chưa xác nhận được kết quả. Hãy tải lại danh sách để kiểm tra.'))
      if (failure instanceof ApiError && (failure.status === 409 || failure.status === 404)) reload()
    } finally {
      inFlight.current = false
      setProcessing(false)
    }
  }

  const columns: TableColumnsType<ReviewRequest> = [
    { title: 'Mã đơn', dataIndex: 'requestCode' },
    { title: 'Nhân viên', key: 'employee', render: (_, row) => `${row.employeeCode} · ${row.employeeName}` },
    { title: 'Phòng ban', dataIndex: 'departmentName', render: (name) => name ?? '—' },
    { title: kind === 'leave' ? 'Thời gian nghỉ' : 'Ngày làm', key: 'period',
      render: (_, row) => 'workDate' in row ? formatDate(row.workDate) : period(row) },
    { title: kind === 'leave' ? 'Số ngày' : 'Giờ đề nghị', key: 'amount',
      render: (_, row) => 'checkType' in row ? `${row.checkType} ${vietnamTime(row.requestedUtc)}${row.requestedOutUtc ? ' · OUT ' + vietnamTime(row.requestedOutUtc) : ''}` : formatDays.format(row.leaveDays) },
    { title: 'Trạng thái', dataIndex: 'status', render: statusTag },
    { title: 'Thao tác', key: 'action', render: (_, row) => <Button onClick={() => open(row)}>
      {row.status === 'Pending' ? 'Xem và xử lý' : 'Xem chi tiết'}
    </Button> },
  ]

  return <div className="attendance-page">
    <Typography.Title id="screen-title" level={2}>{title}</Typography.Title>
    <Card>
      <Space wrap>
        <Input.Search aria-label={`Tìm ${noun}`} placeholder="Mã đơn, mã hoặc tên nhân viên" maxLength={150}
          value={keywordDraft} onChange={(event) => setKeywordDraft(event.target.value)}
          allowClear onSearch={(keyword) => setQuery((previous) => ({ ...previous, keyword: keyword.trim(), page: 1 }))} />
        <Select aria-label="Lọc trạng thái đơn" style={{ minWidth: 150 }} value={query.status ?? 'all'}
          options={[
            { value: 'all', label: 'Tất cả trạng thái' },
            ...Object.entries(requestStatuses).map(([value, { label }]) => ({ value, label })),
          ]}
          onChange={(status: LeaveRequest['status'] | 'all') =>
            setQuery((previous) => ({ ...previous, status: status === 'all' ? undefined : status, page: 1 }))} />
        {canChooseDepartment && <Select<number> aria-label="Lọc phòng ban" style={{ minWidth: 190 }}
          placeholder="Tất cả phòng ban" allowClear value={query.departmentId}
          loading={!departments} disabled={!departments?.items}
          options={departments?.items?.map(({ id, name }) => ({ label: name, value: id }))}
          showSearch={{ optionFilterProp: 'label' }}
          onChange={(departmentId) => setQuery((previous) => ({ ...previous, departmentId, page: 1 }))} />}
        <Button onClick={reload}>Tải lại</Button>
      </Space>
      {canChooseDepartment && departments?.failed && <Alert type="warning" showIcon
        title="Không tải được danh sách phòng ban."
        action={<Button size="small" onClick={() => setDepartmentAttempt((attempt) => attempt + 1)}>Thử lại</Button>} />}
      <Form layout="vertical" onFinish={applyDates} style={{ marginTop: 12 }}>
        <Space wrap align="end">
          <Form.Item label={kind === 'leave' ? 'Ngày nghỉ từ' : 'Ngày làm từ'} htmlFor="review-from" style={{ marginBottom: 0 }}>
            <Input id="review-from" type="date" value={from}
              onChange={(event) => { setFrom(event.target.value); setFilterError('') }} />
          </Form.Item>
          <Form.Item label="Đến ngày" htmlFor="review-to" style={{ marginBottom: 0 }}>
            <Input id="review-to" type="date" value={to}
              onChange={(event) => { setTo(event.target.value); setFilterError('') }} />
          </Form.Item>
          <Button type="primary" htmlType="submit">Áp dụng khoảng ngày</Button>
          <Button type="text" onClick={clearFilters}>Xóa bộ lọc</Button>
        </Space>
      </Form>
      {filterError && <Alert type="error" showIcon title={filterError} role="alert" />}
    </Card>
    {notice && <Alert type="success" showIcon title={notice} role="status" closable onClose={() => setNotice('')} />}
    {current?.error ? <Alert type="error" showIcon title={current.error} role="alert" />
      : <Table rowKey="id" columns={columns} dataSource={current?.rows ?? []} loading={!current} scroll={{ x: 940 }}
          locale={{ emptyText: `Chưa có ${noun} theo bộ lọc.` }}
          pagination={{ current: query.page, pageSize: query.pageSize, total: current?.total ?? 0,
            onChange: (page, pageSize) => setQuery((previous) => ({ ...previous, page, pageSize })) }} />}
    <Modal open={Boolean(selected)} title={rejecting ? `Từ chối ${noun}` : `Chi tiết ${noun}`}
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
              <ConfigProvider theme={{ token: { colorPrimary: '#237804', colorPrimaryHover: '#2f8110', colorPrimaryActive: '#135200' } }}>
                <Button type="primary" loading={processing} onClick={() => { void submit() }}>
                  {kind === 'explanation' ? 'Duyệt và bù công' : 'Duyệt đơn'}
                </Button>
              </ConfigProvider>
            </Space>
        : <Button onClick={() => setSelected(undefined)}>Đóng</Button>}
    >
      {selected && <Descriptions column={1} items={[
        { key: 'code', label: 'Mã đơn', children: selected.requestCode },
        { key: 'employee', label: 'Nhân viên', children: `${selected.employeeCode} · ${selected.employeeName}` },
        ...('workDate' in selected ? [
          { key: 'period', label: 'Ngày làm', children: formatDate(selected.workDate) },
          { key: 'shift', label: 'Ca làm việc', children: selected.startTime && selected.endTime
            ? `${selected.shiftName ?? ''} · ${selected.startTime.slice(0, 5)}–${selected.endTime.slice(0, 5)}` : '—' },
          { key: 'evidence', label: 'Ảnh minh chứng', children: <ExplanationEvidence key={selected.id} id={selected.id} accessToken={accessToken} /> },
          { key: 'request', label: 'Giờ đề nghị', children: `${selected.checkType} ${vietnamTime(selected.requestedUtc)}${selected.requestedOutUtc ? ' · OUT ' + vietnamTime(selected.requestedOutUtc) : ''}` },
          { key: 'punches', label: 'Giờ đã ghi nhận', children:
            `IN: ${vietnamTime(selected.checkInUtc)} · OUT: ${vietnamTime(selected.checkOutUtc)}` },
        ] : [
          { key: 'period', label: 'Thời gian nghỉ', children: period(selected) },
          { key: 'days', label: 'Số ngày nghỉ', children: formatDays.format(selected.leaveDays) },
        ]),
        { key: 'reason', label: kind === 'leave' ? 'Lý do xin nghỉ' : 'Lý do giải trình', children: selected.reason },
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
