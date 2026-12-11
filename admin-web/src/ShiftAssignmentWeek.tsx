import { Button, Empty, Spin } from 'antd'
import { addDays } from './shiftAssignments'
import type { Assignment } from './shiftAssignments'

const weekdays = ['Thứ hai', 'Thứ ba', 'Thứ tư', 'Thứ năm', 'Thứ sáu', 'Thứ bảy', 'Chủ nhật']

type Props = {
  from: string
  loading: boolean
  failed: boolean
  rows: Assignment[]
  selectedId?: number
  onToggle: (row: Assignment) => void
  onCreate?: (date: string) => void
}

export default function ShiftAssignmentWeek({ from, loading, failed, rows, selectedId, onToggle, onCreate }: Props) {
  const days = weekdays.map((name, index) => ({ name, date: addDays(from, index) }))
  const times = [...new Set(rows.map((row) => row.startTime))].sort()
  const bySlot = new Map<string, Assignment[]>()
  for (const row of rows) {
    const key = `${row.workDate}/${row.startTime}`
    const slot = bySlot.get(key)
    if (slot) slot.push(row)
    else bySlot.set(key, [row])
  }

  return <Spin spinning={loading}>
    <div className="assignment-week-scroll" role="region" aria-label="Lịch phân ca từ thứ hai đến chủ nhật" tabIndex={0}>
      <table className="assignment-week-grid">
        <thead><tr>
          <th scope="col">Giờ</th>
          {days.map(({ name, date }) => <th scope="col" key={date}>
            <div className="assignment-week-day">
              <div>{name}<time dateTime={date}>{date.slice(5).split('-').reverse().join('/')}</time></div>
              <Button className="assignment-week-add" type="text" size="small" disabled={loading || !onCreate}
                title="Thêm phân ca" aria-label={`Thêm phân ca ngày ${date.split('-').reverse().join('/')}`}
                onClick={() => onCreate?.(date)}>
                <span aria-hidden="true">+</span>
              </Button>
            </div>
          </th>)}
        </tr></thead>
        <tbody>
          {times.length === 0
            ? <tr><td colSpan={8}><Empty image={Empty.PRESENTED_IMAGE_SIMPLE}
                description={loading ? 'Đang tải…' : failed ? 'Chưa tải được lịch tuần' : 'Tuần này chưa có lượt phân ca theo bộ lọc'} /></td></tr>
            : times.map((time) => <tr key={time}>
                <th scope="row">{time.slice(0, 5)}</th>
                {days.map(({ date }) => <td key={date}>
                  {bySlot.get(`${date}/${time}`)?.map((row) => <button
                    type="button" className="assignment-week-slot" aria-pressed={selectedId === row.id}
                    key={row.id} onClick={() => onToggle(row)}>
                    <strong>{row.employeeCode} · {row.employeeName}</strong>
                    <span>{row.shiftName} · {row.startTime.slice(0, 5)}–{row.endTime.slice(0, 5)}</span>
                    <span>{row.locationName}</span>
                  </button>)}
                </td>)}
              </tr>)}
        </tbody>
      </table>
    </div>
  </Spin>
}
