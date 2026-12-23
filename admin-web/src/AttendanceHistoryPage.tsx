import { useEffect, useState } from 'react'
import { Alert, Button, Card, Form, Input, Segmented, Select, Space, Table, Tag, Typography } from 'antd'
import { CalendarOutlined, FilterOutlined, LeftOutlined, RightOutlined, SearchOutlined, UnorderedListOutlined } from '@ant-design/icons'
import type { TableColumnsType } from 'antd'
import WeekGrid from './WeekGrid'
import AttendanceReportDialog from './AttendanceReportDialog'
import { ApiError } from './api'
import { downloadAttendanceReport, listAttendanceHistory } from './attendanceHistory'
import type { AttendanceShift, HistoryFilters } from './attendanceHistory'
import { addDays, currentDateRange, todayInVietnam, weekRange } from './shiftAssignments'
import type { DateRange } from './shiftAssignments'

const punchTime = new Intl.DateTimeFormat('vi-VN', {
  timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
})

const emptyMessage = 'Tuần này chưa có lượt chấm công hoặc ca nghỉ phép theo bộ lọc.'
const refreshIntervalMs = 30_000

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
  const details = [time]
  if (punch.status === 'EarlyLeave') details.push('Về sớm')
  if (punch.isAdjusted) details.push('Bù công')
  return details.join(' · ')
}

const columns: TableColumnsType<AttendanceShift> = [
  { title: 'Ngày làm', dataIndex: 'workDate', render: displayDate },
  { title: 'Nhân viên', key: 'employee', render: (_, row) => `${row.employeeCode} · ${row.employeeName}` },
  { title: 'Ca làm việc', key: 'shift', render: (_, row) => shiftTime(row) },
  { title: 'Điểm chấm công', dataIndex: 'locationName' },
  { title: 'Giờ vào', dataIndex: 'checkIn', render: (punch, row) => row.isOnLeave && !punch ? '—' : punchLabel(punch) },
  { title: 'Giờ ra', dataIndex: 'checkOut', render: (punch, row) => row.isOnLeave && !punch ? '—' : punchLabel(punch) },
  { title: 'Trạng thái', key: 'status', render: (_, row) => {
    const status = checkInAppearance(row)
    return <Space wrap size={4}>
      {row.isOnLeave && <Tag color="purple">Nghỉ phép</Tag>}
      {(!row.isOnLeave || row.checkIn) && <Tag color={status.color}>{status.label}</Tag>}
    </Space>
  } },
]

type Query = DateRange & HistoryFilters

export default function AttendanceHistoryPage({ accessToken, canExport, openReport }: { accessToken: string; canExport: boolean; openReport?: boolean }) {
  const [form] = Form.useForm<HistoryFilters>()
  const [showReport, setShowReport] = useState(canExport && Boolean(openReport))
  const [exporting, setExporting] = useState<'pdf' | 'xlsx'>()
  const [exportError, setExportError] = useState('')
  const [view, setView] = useState<'list' | 'week'>('week')
  const [query, setQuery] = useState<Query>(() => currentDateRange('week'))
  const [result, setResult] = useState<{ query: Query; token: string; view: typeof view; rows?: AttendanceShift[]; error?: string }>()
  const loading = result?.query !== query || result.token !== accessToken || result.view !== view
  const rows = loading ? [] : result.rows ?? []
  const error = loading ? undefined : result.error
  const today = todayInVietnam()

  useEffect(() => {
    const controller = new AbortController()
    let refreshTimer: number | undefined
    let hasRows = false

    async function load() {
      try {
        const data = await listAttendanceHistory(accessToken, { ...query, includeScheduled: view === 'week' }, controller.signal)
        if (controller.signal.aborted) return
        hasRows = true
        setResult({ rows: data, query, token: accessToken, view })
      } catch (failure: unknown) {
        if (controller.signal.aborted) return
        const status = failure instanceof ApiError ? failure.status : undefined
        if (hasRows && status !== 401 && status !== 403) return
        hasRows = false
        let message = 'Không tải được lịch sử ghi nhận.'
        if (status === 401) message = 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
        if (status === 403) message = 'Bạn không có quyền xem lịch sử ghi nhận.'
        setResult({ error: message, query, token: accessToken, view })
      } finally {
        const currentDate = todayInVietnam()
        if (!controller.signal.aborted && view === 'week' && query.from <= currentDate && currentDate <= query.to) {
          refreshTimer = window.setTimeout(load, refreshIntervalMs)
        }
      }
    }

    void load()
    return () => {
      controller.abort()
      window.clearTimeout(refreshTimer)
    }
  }, [accessToken, query, view])

  async function exportReport(format: 'pdf' | 'xlsx') {
    setExporting(format)
    setExportError('')
    try {
      await downloadAttendanceReport(accessToken, { ...query, includeScheduled: view === 'week' }, format)
    } catch {
      setExportError('Không thể tải báo cáo chấm công. Hãy kiểm tra kết nối và phiên đăng nhập.')
    } finally {
      setExporting(undefined)
    }
  }

  function moveWeek(step: number) {
    setQuery((current) => ({ ...current, ...weekRange(addDays(current.from, step * 7)) }))
  }

  return (
    <div className="attendance-page">
      <div className="attendance-page-header">
        <div>
          <Typography.Title id="screen-title" level={2}>Lịch sử ghi nhận</Typography.Title>
          <Typography.Text type="secondary">Theo dõi và quản lý lịch sử chấm công</Typography.Text>
        </div>
        <Space wrap>
          {canExport && <Button type="primary" onClick={() => setShowReport(true)}>Báo cáo chấm công</Button>}
          <Segmented<'list' | 'week'>
            aria-label="Chế độ xem lịch sử"
            value={view}
            onChange={setView}
            options={[
              { value: 'list', label: 'Danh sách', icon: <UnorderedListOutlined /> },
              { value: 'week', label: 'Lịch tuần', icon: <CalendarOutlined /> },
            ]}
          />
        </Space>
      </div>

      <Card className="attendance-filter-card">
        <Form<HistoryFilters>
          form={form}
          layout="vertical"
          onFinish={(values) => setQuery((current) => ({ ...current, ...values, keyword: values.keyword?.trim() }))}
        >
          <div className="attendance-filter-row">
            <Form.Item className="attendance-filter-keyword" label="Nhân viên" name="keyword">
              <Input prefix={<SearchOutlined />} placeholder="Mã hoặc họ tên" maxLength={150} allowClear />
            </Form.Item>
            <Form.Item className="attendance-filter-status" label="Trạng thái" name="checkInStatus">
              <Select allowClear placeholder="Tất cả" options={[
                { value: 'OnTime', label: 'Đúng giờ' },
                { value: 'Late', label: 'Đi trễ' },
                { value: 'OnLeave', label: 'Nghỉ phép' },
              ]} />
            </Form.Item>
            <Space className="attendance-filter-actions" wrap>
              <Button type="primary" htmlType="submit" icon={<FilterOutlined />}>Áp dụng bộ lọc</Button>
              <Button icon={<CalendarOutlined />} onClick={() => setQuery((current) => ({ ...current, ...currentDateRange('week') }))}>
                Tuần này
              </Button>
              {canExport && <><Button disabled={loading || Boolean(exporting)} loading={exporting === 'pdf'}
                onClick={() => { void exportReport('pdf') }}>Xuất PDF</Button>
              <Button disabled={loading || Boolean(exporting)} loading={exporting === 'xlsx'}
                onClick={() => { void exportReport('xlsx') }}>Xuất Excel</Button></>}
              <Button type="text" onClick={() => {
                form.resetFields()
                setQuery(({ from, to }) => ({ from, to }))
              }}>
                Xóa bộ lọc
              </Button>
            </Space>
          </div>
        </Form>
      </Card>

      {canExport && showReport && <AttendanceReportDialog token={accessToken} selectedWeek={query.from}
        initialKeyword={query.keyword ?? ''} onClose={() => setShowReport(false)} />}
      {exportError && <Alert type="error" title={exportError} showIcon role="alert" />}
      <Card>
        <div className="attendance-week-bar">
          <Button icon={<LeftOutlined />} onClick={() => moveWeek(-1)}>Tuần trước</Button>
          <strong className="attendance-week-label" aria-live="polite">
            <CalendarOutlined /> {displayDate(query.from)} – {displayDate(query.to)}
          </strong>
          <Button icon={<RightOutlined />} iconPosition="end" onClick={() => moveWeek(1)}>Tuần sau</Button>
        </div>

        {error ? (
          <Alert role="alert" type="error" showIcon title={error}
            action={<Button onClick={() => setQuery((current) => ({ ...current }))}>Thử lại</Button>} />
        ) : view === 'list' ? (
          <Table rowKey="id" columns={columns} dataSource={rows} loading={loading} scroll={{ x: 960 }}
            locale={{ emptyText: loading ? 'Đang tải…' : emptyMessage }} />
        ) : (
          <WeekGrid
            from={query.from}
            rows={rows}
            loading={loading}
            label="Lịch sử ghi nhận từ thứ hai đến chủ nhật"
            today={today}
            emptyMessage="Tuần này chưa có ca phân công theo bộ lọc."
            renderCard={(row) => {
              const hasPunch = Boolean(row.checkIn || row.checkOut)
              const status = checkInAppearance(row)
              const tone = row.isOnLeave ? 'on-leave' : status.tone
              const label = hasPunch ? status.label : row.workDate > today ? 'Sắp tới' : 'Chưa chấm công'
              return (
                <div key={row.id} className={`attendance-history-card ${tone}`}>
                  <strong>{row.employeeCode} · {row.employeeName}</strong>
                  <span className="attendance-history-meta">{shiftTime(row)}</span>
                  <span className="attendance-history-meta">{row.locationName}</span>
                  {hasPunch && <>
                    <span className="attendance-history-meta">Vào {punchLabel(row.checkIn)}</span>
                    <span className="attendance-history-meta">Ra {punchLabel(row.checkOut)}</span>
                  </>}
                  {row.isOnLeave && <span className="attendance-history-badge">Nghỉ phép</span>}
                  {(!row.isOnLeave || row.checkIn) && <span className="attendance-history-badge">{label}</span>}
                </div>
              )
            }}
          />
        )}
      </Card>
    </div>
  )
}
