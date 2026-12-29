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
    showEndTime
    label="Lịch phân ca từ thứ hai đến chủ nhật"
    emptyMessage={failed ? 'Chưa tải được lịch tuần' : 'Tuần này chưa có lượt phân ca theo bộ lọc'}
    renderDayAction={(date) => <Button className="assignment-week-add" type="text" size="small" disabled={loading || !onCreate}
      title="Thêm phân ca" aria-label={`Thêm phân ca ngày ${date.split('-').reverse().join('/')}`}
      onClick={() => onCreate?.(date)}>
      <span aria-hidden="true">+</span>
    </Button>}
    renderCard={(row) => <button type="button" className="assignment-week-slot" aria-pressed={selectedId === row.id}
      key={row.id} title={`${row.employeeCode} · ${row.employeeName}`} onClick={() => onToggle(row)}>
      <strong>{row.employeeName}</strong>
      <span>{row.locationName}</span>
    </button>}
  />
}
