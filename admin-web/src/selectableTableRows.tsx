import { Checkbox } from 'antd'
import type { TableColumnsType, TableProps } from 'antd'

type Options<Row> = {
  columns: TableColumnsType<Row>
  selectedId?: number
  disabled: boolean
  rowLabel: (row: Row) => string
  onToggle: (row: Row) => void
}

export function selectableTableRows<Row extends { id: number }>({
  columns, selectedId, disabled, rowLabel, onToggle,
}: Options<Row>): Pick<TableProps<Row>, 'columns' | 'rowClassName' | 'onRow'> {
  const selectionColumn: TableColumnsType<Row>[number] = {
    title: <span className="table-selection-label">Chọn</span>,
    key: 'select',
    width: 52,
    align: 'center',
    render: (_, row) => <span onClick={(event) => event.stopPropagation()}>
      <Checkbox checked={selectedId === row.id} disabled={disabled}
        aria-label={`Chọn ${rowLabel(row)}`} onChange={() => onToggle(row)} />
    </span>,
  }

  return {
    columns: [selectionColumn, ...columns],
    rowClassName: (row) => selectedId === row.id ? 'toggle-table-row ant-table-row-selected' : 'toggle-table-row',
    onRow: (row) => ({ onClick: () => { if (!disabled) onToggle(row) } }),
  }
}
