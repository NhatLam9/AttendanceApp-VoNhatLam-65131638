import { useRef, useState } from 'react'
import { Alert, Form, Input, Modal } from 'antd'
import { departmentError, removeDepartment, saveDepartment } from './departments'
import type { Department, DepartmentInput } from './departments'

export type DepartmentAction = { kind: 'create' } | { kind: 'edit' | 'remove'; department: Department }

type Props = {
  accessToken: string
  action: DepartmentAction
  onCancel: () => void
  onSaved: (code: string) => void
}

export default function DepartmentDialog({ accessToken, action, onCancel, onSaved }: Props) {
  const [form] = Form.useForm<DepartmentInput>()
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const submitting = useRef(false)
  const removing = action.kind === 'remove'
  const inUse = removing && action.department.employeeCount > 0
  const existing = action.kind === 'create' ? undefined : action.department
  const title = action.kind === 'create' ? 'Thêm phòng ban' : removing ? 'Xóa phòng ban' : 'Sửa phòng ban'

  async function submit(input?: DepartmentInput) {
    if (submitting.current || inUse) return
    submitting.current = true
    setSaving(true)
    setError('')
    try {
      if (action.kind === 'remove') {
        await removeDepartment(accessToken, action.department.id)
        onSaved(action.department.code)
      } else if (input) {
        const values = { code: input.code.trim(), name: input.name.trim() }
        await saveDepartment(accessToken, values, existing?.id)
        onSaved(values.code)
      }
    } catch (error) {
      setError(await departmentError(error, 'Không thể lưu thay đổi. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={title} okText={removing ? 'Xóa phòng ban' : 'Lưu phòng ban'} cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving}
      okButtonProps={{ danger: removing, disabled: inUse }}
      cancelButtonProps={{ disabled: saving }}
      onOk={() => { if (removing) void submit(); else form.submit() }}
      onCancel={() => { if (!submitting.current) onCancel() }}>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      {removing ? (
        <>
          <p><strong>{action.department.name}</strong> · {action.department.code}</p>
          {inUse
            ? <Alert type="warning" showIcon title={`Phòng ban còn ${action.department.employeeCount} nhân viên. Hãy chuyển họ sang phòng ban khác trước khi xóa.`} />
            : <p>Phòng ban sẽ bị ẩn khỏi danh sách và không còn xuất hiện trong biểu mẫu nhân viên.</p>}
        </>
      ) : (
        <Form form={form} layout="vertical" disabled={saving} initialValues={existing} onFinish={submit}>
          <Form.Item name="code" label="Mã phòng ban"
            rules={[{ required: true, whitespace: true, max: 30, message: 'Nhập mã phòng ban tối đa 30 ký tự.' }]}>
            <Input maxLength={30} />
          </Form.Item>
          <Form.Item name="name" label="Tên phòng ban"
            rules={[{ required: true, whitespace: true, max: 150, message: 'Nhập tên phòng ban tối đa 150 ký tự.' }]}>
            <Input maxLength={150} />
          </Form.Item>
        </Form>
      )}
    </Modal>
  )
}
