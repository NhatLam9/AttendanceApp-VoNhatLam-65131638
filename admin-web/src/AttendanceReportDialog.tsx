import { useEffect, useState } from 'react'
import { Alert, Button, Form, Input, Modal, Segmented, Select, Space, Tag, Typography } from 'antd'
import { downloadAttendanceMatrix } from './attendanceHistory'
import type { AttendanceReportFormat, AttendanceReportPeriod } from './attendanceHistory'
import { addDays, listAssignmentOptions, todayInVietnam, weekRange } from './shiftAssignments'

import type { AssignmentOptions } from './shiftAssignments'
import { ApiError } from './api'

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
  const [departmentId, setDepartmentId] = useState<number>()
  const [optionsAttempt, setOptionsAttempt] = useState(0)
  const [options, setOptions] = useState<{
    token: string; attempt: number; departments?: AssignmentOptions['departments']; failed?: boolean
  }>()
  const currentOptions = options?.token === token && options.attempt === optionsAttempt ? options : undefined
  const departments = currentOptions?.departments

  useEffect(() => {
    const controller = new AbortController()
    listAssignmentOptions(token, controller.signal)
      .then(({ departments }) => {
        if (!controller.signal.aborted) setOptions({ token, attempt: optionsAttempt, departments })
      })
      .catch(() => {
        if (!controller.signal.aborted) setOptions({ token, attempt: optionsAttempt, failed: true })
      })
    return () => controller.abort()
  }, [token, optionsAttempt])

  const [loading, setLoading] = useState<AttendanceReportFormat | 'summary'>()
  const [error, setError] = useState('')
  const validDate = /^\d{4}-\d{2}-\d{2}$/.test(date) && date >= '1900-01-01' && date <= '9998-12-31'
  const range = validDate ? periodRange(period, date) : undefined

  const validDepartment = departmentId === undefined || departments?.some(({ id }) => id === departmentId)
  const disabled = !range || Boolean(loading) || !departments || !validDepartment

  async function download(output: AttendanceReportFormat | 'summary') {
    if (!range || disabled) return
    setError('')
    setLoading(output)
    try {
      await downloadAttendanceMatrix(token, period, date, keyword.trim(), range,
        output === 'summary' ? 'pdf' : output, { summary: output === 'summary', departmentId })
    } catch (failure) {
      if (failure instanceof ApiError && failure.status === 400) {
        const problem: { detail?: string } | null = await failure.response.json().catch(() => null)
        setError(problem?.detail ?? 'Kỳ báo cáo hoặc phòng ban đã chọn chưa hợp lệ.')
      } else if (failure instanceof ApiError && failure.status === 403) {
        setError('Tài khoản của bạn không có quyền xuất báo cáo cho phòng ban đã chọn.')
      } else {
        setError('Không tải được báo cáo. Kiểm tra kỳ báo cáo hoặc đăng nhập lại nếu phiên đã hết hạn.')
      }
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
      <Form.Item label="Phòng ban" htmlFor="report-department">
        <Select<number> id="report-department" aria-label="Phòng ban" allowClear
          placeholder="Tất cả phòng ban được phép"
          disabled={!departments || Boolean(loading)} loading={!currentOptions}
          value={departmentId} onChange={(value) => { setDepartmentId(value); setError('') }}
          options={departments?.map(({ id, name }) => ({ value: id, label: name }))}
          showSearch={{ optionFilterProp: 'label' }} />
      </Form.Item>
      {currentOptions?.failed && <Alert type="error" showIcon
        title="Không tải được danh sách phòng ban."
        action={<Button size="small" onClick={() => setOptionsAttempt((attempt) => attempt + 1)}>Thử lại</Button>} />}
      {departments && !validDepartment && <Alert type="warning" showIcon
        title="Phòng ban đã chọn không còn trong danh sách. Vui lòng chọn lại." />}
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
        <Button type="primary" disabled={disabled} loading={loading === 'xlsx'}
          onClick={() => { void download('xlsx') }}>Tải Excel</Button>
        {period === 'month' && <Button disabled={disabled} loading={loading === 'summary'}
          onClick={() => { void download('summary') }}>Tải PDF tổng hợp</Button>}
        <Button disabled={disabled} loading={loading === 'pdf'}
          onClick={() => { void download('pdf') }}>{period === 'month' ? 'Tải PDF IN/OUT' : 'Tải PDF'}</Button>
      </Space>
    </Space>
  </Modal>
}
