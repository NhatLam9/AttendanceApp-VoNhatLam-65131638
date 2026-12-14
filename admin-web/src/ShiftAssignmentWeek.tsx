import { Button } from 'antd'
import WeekGrid from './WeekGrid'
import type { Assignment } from './shiftAssignments'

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
  return <WeekGrid from={from} rows={rows} loading={loading}
    label="Lịch phân ca từ thứ hai đến chủ nhật"
    emptyMessage={failed ? 'Chưa tải được lịch tuần' : 'Tuần này chưa có lượt phân ca theo bộ lọc'}
    renderDayAction={(date) => <Button className="assignment-week-add" type="text" size="small" disabled={loading || !onCreate}
      title="Thêm phân ca" aria-label={`Thêm phân ca ngày ${date.split('-').reverse().join('/')}`}
      onClick={() => onCreate?.(date)}>
      <span aria-hidden="true">+</span>
    </Button>}
    renderCard={(row) => <button type="button" className="assignment-week-slot" aria-pressed={selectedId === row.id}
      key={row.id} onClick={() => onToggle(row)}>
      <strong>{row.employeeCode} · {row.employeeName}</strong>
      <span>{row.shiftName} · {row.startTime.slice(0, 5)}–{row.endTime.slice(0, 5)}</span>
      <span>{row.locationName}</span>
    </button>}
  />
}
