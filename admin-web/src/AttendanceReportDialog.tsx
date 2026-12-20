import { useState } from 'react'
import { Alert, Button, Form, Input, Modal, Segmented, Space, Tag, Typography } from 'antd'
import { downloadAttendanceMatrix } from './attendanceHistory'
import type { AttendanceReportFormat, AttendanceReportPeriod } from './attendanceHistory'
import { addDays, todayInVietnam, weekRange } from './shiftAssignments'

function periodRange(period: AttendanceReportPeriod, date: string) {
  if (period === 'week') return weekRange(date)
  const from = `${date.slice(0, 7)}-01`
  const lastDay = new Date(`${from}T00:00:00Z`)
  lastDay.setUTCMonth(lastDay.getUTCMonth() + 1, 0)
  return { from, to: lastDay.toISOString().slice(0, 10) }
}

function displayDate(date: string) {
  return date.split('-').reverse().join('/')
}

export default function AttendanceReportDialog({ token, selectedWeek, initialKeyword, onClose }: {
  token: string; selectedWeek: string; initialKeyword: string; onClose: () => void
}) {
  const [period, setPeriod] = useState<AttendanceReportPeriod>('week')
  const [date, setDate] = useState(() => {
    const today = todayInVietnam()
    return today >= selectedWeek && today <= addDays(selectedWeek, 6) ? today : selectedWeek
  })
  const [keyword, setKeyword] = useState(initialKeyword)
  const [loading, setLoading] = useState<AttendanceReportFormat | 'summary'>()
  const [error, setError] = useState('')
  const validDate = /^\d{4}-\d{2}-\d{2}$/.test(date) && date >= '1900-01-01' && date <= '9998-12-31'
  const range = validDate ? periodRange(period, date) : undefined

  async function download(output: AttendanceReportFormat | 'summary') {
    if (!range || loading) return
    setError('')
    setLoading(output)
    try {
      await downloadAttendanceMatrix(token, period, date, keyword.trim(), range,
        output === 'summary' ? 'pdf' : output, output === 'summary')
    } catch {
      setError('Không tải được báo cáo. Kiểm tra kỳ báo cáo hoặc đăng nhập lại nếu phiên đã hết hạn.')
    } finally {
      setLoading(undefined)
    }
  }

  return <Modal open title="Báo cáo chấm công" onCancel={onClose} footer={null}>
    <Form layout="vertical">
      <Form.Item label="Kỳ báo cáo">
        <Segmented<AttendanceReportPeriod> aria-label="Kỳ báo cáo" value={period}
          onChange={setPeriod} options={[{ value: 'week', label: 'Tuần' }, { value: 'month', label: 'Tháng' }]} />
      </Form.Item>
      <Form.Item label={period === 'week' ? 'Ngày trong tuần' : 'Tháng báo cáo'} htmlFor="report-date">
        <Input id="report-date" type={period === 'week' ? 'date' : 'month'}
          value={period === 'week' ? date : date.slice(0, 7)}
          min={period === 'week' ? '1900-01-01' : '1900-01'} max={period === 'week' ? '9998-12-31' : '9998-12'}
          onChange={(event) => {
            const value = event.target.value
            setDate(value && period === 'month' ? `${value}-01` : value)
          }} />
      </Form.Item>
      <Form.Item label="Nhân viên" htmlFor="report-keyword">
        <Input id="report-keyword" value={keyword} onChange={(event) => setKeyword(event.target.value)}
          allowClear maxLength={150} placeholder="Mã hoặc họ tên. Để trống để lấy tất cả." />
      </Form.Item>
    </Form>
    <Space orientation="vertical" size="middle" style={{ display: 'flex' }}>
      {range && <Typography.Text strong>{displayDate(range.from)} – {displayDate(range.to)}</Typography.Text>}
      <Space wrap>
        <Tag color="gold">Nghỉ phép đã duyệt</Tag>
        <Tag color="red">Ca đã kết thúc, thiếu IN/OUT</Tag>
      </Space>
      {period === 'month' && <Typography.Text type="secondary">
        Tệp Excel có thêm bảng Tổng hợp công tháng theo nhân viên.
      </Typography.Text>}
      {error && <Alert type="error" title={error} showIcon role="alert" />}
      <Space wrap>
        <Button type="primary" disabled={!range || Boolean(loading)} loading={loading === 'xlsx'}
          onClick={() => { void download('xlsx') }}>Tải Excel</Button>
        {period === 'month' && <Button disabled={!range || Boolean(loading)} loading={loading === 'summary'}
          onClick={() => { void download('summary') }}>Tải PDF tổng hợp</Button>}
        <Button disabled={!range || Boolean(loading)} loading={loading === 'pdf'}
          onClick={() => { void download('pdf') }}>{period === 'month' ? 'Tải PDF IN/OUT' : 'Tải PDF'}</Button>
      </Space>
    </Space>
  </Modal>
}
