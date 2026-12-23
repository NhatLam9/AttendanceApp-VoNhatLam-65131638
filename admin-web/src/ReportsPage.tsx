import { useState } from 'react'
import { Button, Card, Typography } from 'antd'
import { DownloadOutlined } from '@ant-design/icons'
import AttendanceReportDialog from './AttendanceReportDialog'
import { todayInVietnam, weekRange } from './shiftAssignments'

export default function ReportsPage({ accessToken, openExport }: { accessToken: string; openExport?: boolean }) {
  const [open, setOpen] = useState(Boolean(openExport))

  return <section className="attendance-page">
    <Typography.Title id="screen-title" level={2}>Báo cáo chấm công</Typography.Title>
    <Card title="Báo cáo theo kỳ">
      <Typography.Paragraph>Chọn tuần hoặc tháng, phòng ban và nhân viên để xuất bảng công PDF hoặc Excel.</Typography.Paragraph>
      <Button type="primary" icon={<DownloadOutlined />} onClick={() => setOpen(true)}>Chọn kỳ và xuất báo cáo</Button>
    </Card>
    {open && <AttendanceReportDialog token={accessToken} selectedWeek={weekRange(todayInVietnam()).from}
      initialKeyword="" onClose={() => setOpen(false)} />}
  </section>
}
