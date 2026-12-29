import type { ReactNode } from 'react'
import { Empty, Spin } from 'antd'
import { addDays } from './shiftAssignments'

const weekdays = ['Thứ hai', 'Thứ ba', 'Thứ tư', 'Thứ năm', 'Thứ sáu', 'Thứ bảy', 'Chủ nhật']

type WeekRow = { id: number; workDate: string; startTime: string; endTime: string }

type Props<Row> = {
  from: string
  today?: string
  rows: Row[]
  loading: boolean
  label: string
  emptyMessage: string
  renderCard: (row: Row) => ReactNode
  renderDayAction?: (date: string) => ReactNode
  showEndTime?: boolean
}

export default function WeekGrid<Row extends WeekRow>({
  from, today, rows, loading, label, emptyMessage, renderCard, renderDayAction, showEndTime = false,
}: Props<Row>) {
  const days = weekdays.map((name, index) => {
    const date = addDays(from, index)
    return { name, date, className: today && date > today ? 'assignment-week-future' : undefined }
  })
  const slotTime = (row: Row) => showEndTime ? `${row.startTime}/${row.endTime}` : row.startTime
  const times = [...new Set(rows.map(slotTime))].sort()
  const bySlot = new Map<string, Row[]>()
  for (const row of rows) {
    const key = `${row.workDate}/${slotTime(row)}`
    const slot = bySlot.get(key)
    if (slot) slot.push(row)
    else bySlot.set(key, [row])
  }

  return <Spin spinning={loading}>
    <div className="assignment-week-scroll" role="region" aria-label={label} tabIndex={0}>
      <table className={showEndTime ? 'assignment-week-grid assignment-week-grid--ranges' : 'assignment-week-grid'}>
        <thead><tr>
          <th scope="col">Giờ</th>
          {days.map(({ name, date, className }) => <th scope="col" key={date} className={className}>
            <div className={renderDayAction ? 'assignment-week-day' : undefined}>
              <div>{name}<time dateTime={date}>{date.slice(5).split('-').reverse().join('/')}</time></div>
              {renderDayAction?.(date)}
            </div>
          </th>)}
        </tr></thead>
        <tbody>
          {times.length === 0
            ? <tr><td colSpan={8}><Empty image={Empty.PRESENTED_IMAGE_SIMPLE}
                description={loading ? 'Đang tải…' : emptyMessage} /></td></tr>
            : times.map((time) => {
                const [start, end] = time.split('/')
                return <tr key={time}>
                  <th scope="row">{end ? <div className="assignment-week-hours">
                    <span>Vào {start.slice(0, 5)}</span>
                    <span>Ra {end.slice(0, 5)}</span>
                  </div> : start.slice(0, 5)}</th>
                  {days.map(({ date, className }) => <td key={date} className={className}>
                    {bySlot.get(`${date}/${time}`)?.map(renderCard)}
                  </td>)}
                </tr>
              })}
        </tbody>
      </table>
    </div>
  </Spin>
}
