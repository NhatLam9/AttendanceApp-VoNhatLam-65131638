import { useRef, useState } from 'react'
import { Alert, Form, Input, Modal } from 'antd'
import { employeeActionError, removeEmployee, resetEmployeePassword, setEmployeeLocked } from './employees'
import type { Employee } from './employees'

export type EmployeeAction = 'lock' | 'unlock' | 'password' | 'remove'

const titles = {
  lock: 'Khóa tài khoản',
  unlock: 'Mở khóa tài khoản',
  password: 'Đặt lại mật khẩu',
  remove: 'Xóa nhân viên',
}

const descriptions = {
  lock: 'Nhân viên sẽ bị đăng xuất và không thể đăng nhập cho đến khi tài khoản được mở khóa.',
  unlock: 'Nhân viên có thể đăng nhập lại bằng mật khẩu hiện tại.',
  password: 'Các phiên hiện tại sẽ kết thúc sau khi lưu mật khẩu mới.',
  remove: 'Hồ sơ sẽ ẩn khỏi danh sách và tài khoản sẽ mất quyền truy cập.',
}

type Props = {
  accessToken: string
  employee: Employee
  action: EmployeeAction
  onCancel: () => void
  onSaved: () => void
}

type PasswordValues = { password: string; confirmation: string }

export default function EmployeeActionModal({ accessToken, employee, action, onCancel, onSaved }: Props) {
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const submitting = useRef(false)
  const [form] = Form.useForm<PasswordValues>()

  async function submit(values?: PasswordValues) {
    if (submitting.current) return
    submitting.current = true
    setSaving(true)
    setError('')

    try {
      switch (action) {
        case 'lock':
        case 'unlock':
          await setEmployeeLocked(accessToken, employee.id, action === 'lock')
          break
        case 'password':
          if (!values) return
          await resetEmployeePassword(accessToken, employee.id, values.password)
          break
        case 'remove':
          await removeEmployee(accessToken, employee.id)
          break
      }
      onSaved()
    } catch (error) {
      setError(await employeeActionError(error, 'Thao tác chưa hoàn tất. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={titles[action]} okText={titles[action]} cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving}
      okButtonProps={{ danger: action === 'remove' || action === 'lock' }}
      cancelButtonProps={{ disabled: saving }}
      onOk={() => { if (action === 'password') form.submit(); else void submit() }}
      onCancel={() => { if (!submitting.current) onCancel() }}>
      <p><strong>{employee.fullName}</strong> · {employee.employeeCode}</p>
      <p>{descriptions[action]}</p>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      {action === 'password' && (
        <Form form={form} layout="vertical" disabled={saving} onFinish={submit}>
          <Form.Item name="password" label="Mật khẩu mới"
            rules={[{ required: true, whitespace: true, min: 8, max: 128, message: 'Nhập mật khẩu từ 8 đến 128 ký tự.' }]}>
            <Input.Password maxLength={128} autoComplete="new-password" />
          </Form.Item>
          <Form.Item name="confirmation" label="Nhập lại mật khẩu mới" dependencies={['password']}
            rules={[
              { required: true, message: 'Nhập lại mật khẩu mới.' },
              ({ getFieldValue }) => ({ validator: (_, value) => !value || value === getFieldValue('password')
                ? Promise.resolve() : Promise.reject(new Error('Mật khẩu nhập lại chưa khớp.')) }),
            ]}>
            <Input.Password maxLength={128} autoComplete="new-password" />
          </Form.Item>
        </Form>
      )}
    </Modal>
  )
}
