import { useRef, useState } from 'react'
import { Alert, Form, Input, Modal, Select } from 'antd'
import { createEmployee, employeeActionError, updateEmployee } from './employees'
import type { CreateEmployeeInput, EmployeeDetails, EmployeeFilters, EmployeeProfileInput } from './employees'

type Props = {
  accessToken: string
  filters: EmployeeFilters
  employee?: EmployeeDetails
  ownAccount?: boolean
  onCancel: () => void
  onSaved: (employeeCode: string) => void
}

export default function EmployeeProfileModal({ accessToken, filters, employee, ownAccount, onCancel, onSaved }: Props) {
  const [form] = Form.useForm<CreateEmployeeInput>()
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const submitting = useRef(false)

  async function submit(values: CreateEmployeeInput) {
    if (submitting.current) return

    submitting.current = true
    setSaving(true)
    setError('')
    try {
      const profile: EmployeeProfileInput = {
        fullName: values.fullName.trim(),
        email: values.email?.trim() || undefined,
        phone: values.phone?.trim() || undefined,
        departmentId: values.departmentId,
        positionId: values.positionId,
        roleId: ownAccount && employee ? employee.roleId : values.roleId,
      }
      if (employee) {
        await updateEmployee(accessToken, employee.id, profile)
        onSaved(employee.employeeCode)
      } else {
        const created = await createEmployee(accessToken, {
          ...profile,
          employeeCode: values.employeeCode.trim(),
          username: values.username.trim(),
          password: values.password,
        })
        onSaved(created.employeeCode)
      }
    } catch (error) {
      setError(await employeeActionError(error, 'Không lưu được nhân viên. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={employee ? 'Sửa hồ sơ nhân viên' : 'Thêm nhân viên'} okText="Lưu nhân viên" cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving} cancelButtonProps={{ disabled: saving }}
      onOk={() => form.submit()} onCancel={() => { if (!submitting.current) onCancel() }}>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      <Form form={form} layout="vertical" disabled={saving} onFinish={submit}
        initialValues={employee ? {
          ...employee,
          departmentId: employee.departmentId ?? undefined,
          positionId: employee.positionId ?? undefined,
          email: employee.email ?? undefined,
          phone: employee.phone ?? undefined,
        } : { roleId: filters.roles.find((role) => role.code === 'EMPLOYEE')?.id }}>
        <div className="employee-form-fields">
          <Form.Item name="employeeCode" label="Mã nhân viên"
            rules={[{ required: true, whitespace: true, max: 30, message: 'Nhập mã nhân viên tối đa 30 ký tự.' }]}>
            <Input maxLength={30} readOnly={Boolean(employee)} />
          </Form.Item>
          <Form.Item name="fullName" label="Họ và tên"
            rules={[{ required: true, whitespace: true, max: 150, message: 'Nhập họ và tên tối đa 150 ký tự.' }]}>
            <Input maxLength={150} />
          </Form.Item>
          <Form.Item name="username" label="Tên đăng nhập"
            rules={[{ required: true, whitespace: true, max: 50, message: 'Nhập tên đăng nhập tối đa 50 ký tự.' }]}>
            <Input maxLength={50} autoComplete="off" readOnly={Boolean(employee)} />
          </Form.Item>
          {!employee && <Form.Item name="password" label="Mật khẩu ban đầu"
            rules={[{ required: true, whitespace: true, min: 8, max: 128, message: 'Nhập mật khẩu từ 8 đến 128 ký tự.' }]}>
            <Input.Password maxLength={128} autoComplete="new-password" />
          </Form.Item>}
          <Form.Item name="email" label="Email"
            rules={[{ type: 'email', transform: (value?: string) => value?.trim(), message: 'Email không hợp lệ.' }]}>
            <Input maxLength={150} inputMode="email" />
          </Form.Item>
          <Form.Item name="phone" label="Số điện thoại">
            <Input maxLength={20} inputMode="tel" />
          </Form.Item>
          <Form.Item name="departmentId" label="Phòng ban">
            <Select allowClear placeholder="Chọn phòng ban"
              options={filters.departments.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
          <Form.Item name="positionId" label="Chức vụ">
            <Select allowClear placeholder="Chọn chức vụ"
              options={filters.positions.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
          <Form.Item name="roleId" label="Vai trò" rules={[{ required: true, message: 'Chọn vai trò.' }]}>
            <Select placeholder="Chọn vai trò" disabled={ownAccount || saving}
              options={filters.roles.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
        </div>
      </Form>
    </Modal>
  )
}
