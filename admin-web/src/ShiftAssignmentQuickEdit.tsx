import { Dropdown } from 'antd'
import type { ComponentPropsWithRef, ReactElement } from 'react'

export type AssignmentQuickEditActions = {
  open: boolean
  onOpenChange: (open: boolean) => void
  onEdit: () => void
}

export default function ShiftAssignmentQuickEdit({ actions, children }: {
  actions?: AssignmentQuickEditActions
  children: ReactElement
}) {
  if (!actions) return children

  return <Dropdown trigger={['contextMenu']} open={actions.open} onOpenChange={actions.onOpenChange}
    autoFocus menu={{
      items: [{ key: 'edit', label: 'Sửa lượt phân ca' }],
      onClick: actions.onEdit,
    }}>
    {children}
  </Dropdown>
}

export type ShiftAssignmentRowProps = ComponentPropsWithRef<'tr'> & { quickEdit?: AssignmentQuickEditActions }

export function ShiftAssignmentRow({ quickEdit, ...rowProps }: ShiftAssignmentRowProps) {
  return <ShiftAssignmentQuickEdit actions={quickEdit}><tr {...rowProps} /></ShiftAssignmentQuickEdit>
}
