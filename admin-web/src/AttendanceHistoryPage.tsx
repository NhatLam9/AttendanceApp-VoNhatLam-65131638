import { useEffect, useState } from 'react'
import { Alert, Button, Card, Form, Input, Segmented, Select, Space, Table, Tag, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import WeekGrid from './WeekGrid'
import { ApiError } from './api'
import { listAttendanceHistory } from './attendanceHistory'
import type { AttendanceShift, HistoryFilters } from './attendanceHistory'
import { addDays, currentDateRange, weekRange } from './shiftAssignments'
import type { DateRange } from './shiftAssignments'

const punchTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
})

const emptyMessage = 'Tuần này chưa có ghi nhận theo bộ lọc.'

function displayDate(date: string) {
  return date.split('-').reverse().join('/')
}

function shiftTime(row: AttendanceShift) {
  return `${row.shiftName} · ${row.startTime.slice(0, 5)}–${row.endTime.slice(0, 5)}`
}

function checkInAppearance(row: AttendanceShift) {
  if (row.checkIn?.status === 'Late') {
    const minutes = row.checkIn.lateMinutes
    return { tone: 'late', color: 'gold', label: minutes > 0 ? `Đi trễ ${minutes} phút` : 'Đi trễ' }
  }
  if (row.checkIn?.status === 'OnTime') return { tone: 'on-time', color: 'green', label: 'Đúng giờ' }
  return { tone: 'no-check-in', color: 'default', label: 'Chưa ghi nhận vào' }
}

function punchLabel(punch: AttendanceShift['checkIn']) {
  if (!punch) return 'Chưa ghi nhận'
  const time = punchTime.format(new Date(punch.checkTime))
  return punch.status === 'EarlyLeave' ? `${time} · Về sớm` : time
}

const columns: TableColumnsType<AttendanceShift> = [
  { title: 'Ngày làm', dataIndex: 'workDate', render: displayDate },
  { title: 'Nhân viên', key: 'employee', render: (_, row) => `${row.employeeCode} · ${row.employeeName}` },
  { title: 'Ca làm việc', key: 'shift', render: (_, row) => shiftTime(row) },
  { title: 'Điểm chấm công', dataIndex: 'locationName' },
  { title: 'Giờ vào', dataIndex: 'checkIn', render: punchLabel },
  { title: 'Giờ ra', dataIndex: 'checkOut', render: punchLabel },
  { title: 'Trạng thái vào', key: 'status', render: (_, row) => {
    const status = checkInAppearance(row)
    return <Tag color={status.color}>{status.label}</Tag>
  } },
]

type Query = DateRange & HistoryFilters

export default function AttendanceHistoryPage({ accessToken }: { accessToken: string }) {
  const [form] = Form.useForm<HistoryFilters>()
  const [view, setView] = useState<'list' | 'week'>('week')
  const [query, setQuery] = useState<Query>(() => currentDateRange('week'))
  const [result, setResult] = useState<{ query: Query; token: string; rows?: AttendanceShift[]; error?: string }>()
  const loading = result?.query !== query || result.token !== accessToken
  const rows = loading ? [] : result.rows ?? []
  const error = loading ? undefined : result.error

  useEffect(() => {
    const controller = new AbortController()
    listAttendanceHistory(accessToken, query, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setResult({ rows: data, query, token: accessToken })
      })
      .catch((failure: unknown) => {
        if (controller.signal.aborted) return
        let message = 'Không tải được lịch sử ghi nhận.'
        if (failure instanceof ApiError && failure.status === 401) message = 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
        if (failure instanceof ApiError && failure.status === 403) message = 'Bạn không có quyền xem lịch sử ghi nhận.'
        setResult({ error: message, query, token: accessToken })
      })
    return () => controller.abort()
  }, [accessToken, query])

  function moveWeek(step: number) {
    setQuery((current) => ({ ...current, ...weekRange(addDays(current.from, step * 7)) }))
  }

  return <Card>
    <Typography.Title id="screen-title" level={2}>Lịch sử ghi nhận</Typography.Title>
    <Form<HistoryFilters> form={form} layout="vertical"
      onFinish={(values) => setQuery((current) => ({ ...current, ...values, keyword: values.keyword?.trim() }))}>
      <div className="assignment-filters attendance-history-filters">
        <Form.Item label="Nhân viên" name="keyword">
          <Input placeholder="Mã hoặc họ tên" maxLength={150} allowClear />
        </Form.Item>
        <Form.Item label="Trạng thái vào" name="checkInStatus">
          <Select allowClear placeholder="Tất cả" options={[
            { value: 'OnTime', label: 'Đúng giờ' },
            { value: 'Late', label: 'Đi trễ' },
          ]} />
        </Form.Item>
      </div>
      <Space wrap>
        <Button type="primary" htmlType="submit">Áp dụng bộ lọc</Button>
        <Button onClick={() => setQuery((current) => ({ ...current, ...currentDateRange('week') }))}>Tuần này</Button>
        <Button onClick={() => {
          form.resetFields()
          setQuery(({ from, to }) => ({ from, to }))
        }}>Xóa bộ lọc</Button>
      </Space>
    </Form>
    <div className="assignment-view-bar">
      <Segmented<'list' | 'week'> aria-label="Chế độ xem lịch sử" value={view} onChange={setView}
        options={[{ value: 'list', label: 'Danh sách' }, { value: 'week', label: 'Lịch tuần' }]} />
      <Space wrap>
        <Button onClick={() => moveWeek(-1)}>Tuần trước</Button>
        <strong aria-live="polite">{displayDate(query.from)} – {displayDate(query.to)}</strong>
        <Button onClick={() => moveWeek(1)}>Tuần sau</Button>
      </Space>
    </div>
    {error ? <Alert role="alert" type="error" showIcon title={error}
      action={<Button onClick={() => setQuery((current) => ({ ...current }))}>Thử lại</Button>} />
      : view === 'list'
      ? <Table rowKey="id" columns={columns} dataSource={rows} loading={loading} scroll={{ x: 960 }}
          locale={{ emptyText: loading ? 'Đang tải…' : emptyMessage }} />
      : <WeekGrid from={query.from} rows={rows} loading={loading}
          label="Lịch sử ghi nhận từ thứ hai đến chủ nhật" emptyMessage={emptyMessage}
          renderCard={(row) => {
            const status = checkInAppearance(row)
            return <div key={row.id} className={`attendance-history-card ${status.tone}`}>
              <strong>{row.employeeCode} · {row.employeeName}</strong>
              <span>{shiftTime(row)}</span>
              <span>{row.locationName}</span>
              <span>Vào {punchLabel(row.checkIn)}</span>
              <span>Ra {punchLabel(row.checkOut)}</span>
              <strong>{status.label}</strong>
            </div>
          }} />}
  </Card>
}
