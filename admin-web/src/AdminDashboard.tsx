import { useEffect, useState } from 'react'
import { Alert, Button, Card, Empty, List, Space, Statistic, Tag, Typography } from 'antd'
import { DownloadOutlined, PlusOutlined, ReloadOutlined } from '@ant-design/icons'
import { request } from './api'
import { canOpenRoute } from './adminRoute'
import type { AdminRoute } from './adminRoute'
import type { PendingDashboard } from './dashboardPending'

type AttendanceDay = { workDate: string; assigned: number; checkedIn: number; late: number; missing: number; onLeave: number }
type Dashboard = {
  date: string
  allDepartments: boolean
  today: { assigned: number; checkedIn: number | null; late: number | null; missing: number | null; onLeave: number | null } | null
  attendance: AttendanceDay[]
}

const formatDate = (date: string) => date.split('-').reverse().join('/')
const sentOn = new Intl.DateTimeFormat('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh', dateStyle: 'short' })

function AttendanceChart({ days }: { days: AttendanceDay[] }) {
  const scale = Math.max(1, ...days.map(({ assigned }) => assigned))
  return <div>
    <div className="dashboard-chart">
      {days.map((day) => {
        const caption = `${formatDate(day.workDate)} · ${day.checkedIn}/${day.assigned} đã vào`
        return <div className="dashboard-chart-day" key={day.workDate} aria-label={caption} title={caption}>
          <span className="dashboard-chart-value">{day.checkedIn}/{day.assigned}</span>
          <div className="dashboard-chart-track" aria-hidden="true">
            <div className="dashboard-chart-assigned" style={{ height: `${day.assigned * 100 / scale}%` }}>
              <div className="dashboard-chart-in" style={{ height: `${day.assigned ? day.checkedIn * 100 / day.assigned : 0}%` }} />
            </div>
          </div>
          <span>{formatDate(day.workDate).slice(0, 5)}</span>
        </div>
      })}
    </div>
    <div className="dashboard-chart-legend">
      <span><i />Đã vào</span>
      <span><i />Được phân ca</span>
    </div>
  </div>
}

export default function AdminDashboard({ accessToken, permissions, pending, onNavigate, onRefreshPending }: {
  accessToken: string
  permissions: string[]
  pending?: PendingDashboard
  onNavigate: (route: AdminRoute) => void
  onRefreshPending: () => void
}) {
  const [attempt, setAttempt] = useState(0)
  const [result, setResult] = useState<{ token: string; attempt: number; data?: Dashboard }>()
  const current = result?.token === accessToken && result.attempt === attempt ? result : undefined
  const data = current?.data
  const today = data?.today
  const canAdd = permissions.includes('assignments.manage') && canOpenRoute({ section: 'assignments' }, permissions)
  const canExport = canOpenRoute({ section: 'reports' }, permissions)
  const canReview = permissions.includes('leave.review') || permissions.includes('explanations.review')

  useEffect(() => {
    const controller = new AbortController()
    request('admin/dashboard', { headers: { Authorization: `Bearer ${accessToken}` }, signal: controller.signal })
      .then((response) => response.json() as Promise<Dashboard>)
      .then((data) => { if (!controller.signal.aborted) setResult({ token: accessToken, attempt, data }) })
      .catch(() => { if (!controller.signal.aborted) setResult({ token: accessToken, attempt }) })
    return () => controller.abort()
  }, [accessToken, attempt])

  function refresh() {
    setAttempt((value) => value + 1)
    onRefreshPending()
  }

  return <div className="dashboard-page">
    <div className="dashboard-heading">
      <div>
        <Typography.Title id="screen-title" level={2}>Tổng quan chấm công</Typography.Title>
        <Space>
          {data && <Typography.Text type="secondary">
            {formatDate(data.date)} · {data.allDepartments ? 'Tất cả phòng ban' : 'Phòng ban của bạn'}
          </Typography.Text>}
          <Button type="text" icon={<ReloadOutlined />} aria-label="Làm mới số liệu"
            title="Làm mới số liệu" loading={!current} onClick={refresh} />
        </Space>
      </div>
      <Space wrap>
        {canAdd && today?.assigned !== 0 && <Button type="primary" icon={<PlusOutlined />}
          onClick={() => onNavigate({ section: 'assignments', create: true })}>Thêm phân ca</Button>}
        {canExport && <Button icon={<DownloadOutlined />}
          onClick={() => onNavigate({ section: 'reports', export: true })}>Xuất báo cáo</Button>}
      </Space>
    </div>
    {!current && <Card loading />}
    {current && !data && <Alert type="error" showIcon title="Không tải được tổng quan."
      action={<Button onClick={refresh}>Tải lại</Button>} />}
    {today && <>
      {today.assigned === 0 && <Alert type="info" showIcon title="Hôm nay chưa phân ca"
        action={canAdd && <Button onClick={() => onNavigate({ section: 'assignments', create: true })}>Thêm phân ca</Button>} />}
      <div className="dashboard-metrics">
        <Card><Statistic title={today.checkedIn === null ? 'Được phân ca' : 'Đã vào / Được phân ca'}
          value={today.checkedIn === null ? today.assigned : `${today.checkedIn}/${today.assigned}`} /></Card>
        {today.late !== null && <Card><Statistic title="Đi muộn" value={today.late} /></Card>}
        {today.missing !== null && <Card><Statistic title="Chưa chấm công" value={today.missing} /></Card>}
        {today.onLeave !== null && <Card><Statistic title="Đang nghỉ phép" value={today.onLeave} /></Card>}
      </div>
    </>}
    <div className="dashboard-detail">
      {canReview && <Card title="Cần xử lý" extra={pending && <Tag color="gold">{pending.total} đơn</Tag>}>
        {pending ? <List dataSource={pending.items} locale={{ emptyText: 'Không có đơn chờ duyệt' }}
          renderItem={(item) => <List.Item actions={[
            <Button key="open" type="link" onClick={() => onNavigate({
              section: item.kind === 'LEAVE' ? 'leave-requests' : 'explanations', keyword: item.code,
            })}>Xem đơn</Button>,
          ]}>
            <List.Item.Meta title={item.employeeName}
              description={`${item.kind === 'LEAVE' ? 'Nghỉ phép' : 'Giải trình'} · ${item.code} · ${sentOn.format(new Date(item.createdUtc))}`} />
          </List.Item>} /> : <Empty image={Empty.PRESENTED_IMAGE_SIMPLE} description="Chưa có số liệu đơn chờ duyệt" />}
      </Card>}
      {Boolean(data?.attendance.length) && data && <Card title="Chấm công 7 ngày">
        <AttendanceChart days={data.attendance} />
      </Card>}
    </div>
  </div>
}
