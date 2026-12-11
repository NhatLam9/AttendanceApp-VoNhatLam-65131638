import { useEffect, useRef, useState } from 'react'
import { Alert, Checkbox, Form, Input, Modal, Radio, Select } from 'antd'
import type { SelectProps } from 'antd'
import { assignmentError, listAssignmentEmployees, saveAssignments, todayInVietnam, updateAssignment, validAssignmentRange } from './shiftAssignments'
import type { Assignment, AssignmentInput, AssignmentOptions, DateRange } from './shiftAssignments'

type Fields = AssignmentInput & { target: 'employee' | 'department' }
type Props = {
  accessToken: string
  options: AssignmentOptions
  assignment?: Assignment
  defaultDate?: string
  onCancel: () => void
  onSaved: (range: DateRange, count: number) => void
}

function EmployeePicker({ accessToken, ...props }: SelectProps<number> & { accessToken: string }) {
  const [term, setTerm] = useState('')
  const [result, setResult] = useState<{ term: string; token: string; options: { value: number; label: string }[]; error?: string }>()
  const loading = result?.term !== term || result.token !== accessToken

  useEffect(() => {
    const controller = new AbortController()
    const timer = window.setTimeout(() => {
      listAssignmentEmployees(accessToken, term.trim(), controller.signal)
        .then((items) => {
          if (!controller.signal.aborted) setResult({
            term, token: accessToken, options: items.map((item) => ({ value: item.id, label: `${item.code} · ${item.name}` })),
          })
        })
        .catch(async (error: unknown) => {
          const message = await assignmentError(error, 'Không tải được nhân viên. Hãy tìm lại.')
          if (!controller.signal.aborted) setResult({ term, token: accessToken, options: [], error: message })
        })
    }, 250)
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [accessToken, term])

  return <Select<number> {...props} loading={loading} options={loading ? [] : result.options}
    showSearch={{ filterOption: false, onSearch: setTerm }} aria-label="Nhân viên"
    placeholder="Tìm theo mã hoặc tên"
    notFoundContent={loading ? 'Đang tải…' : result.error ?? 'Không tìm thấy nhân viên'} />
}

export default function ShiftAssignmentDialog({ accessToken, options, assignment, defaultDate, onCancel, onSaved }: Props) {
  const [form] = Form.useForm<Fields>()
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const submitting = useRef(false)
  const target = Form.useWatch('target', form) ?? 'employee'
  const firstDate = defaultDate ?? todayInVietnam()

  async function submit(values: Fields) {
    if (submitting.current) return
    submitting.current = true
    setSaving(true)
    setError('')
    try {
      if (assignment) {
        await updateAssignment(accessToken, assignment.id, {
          workDate: values.from, shiftId: values.shiftId, locationId: values.locationId,
        })
        onSaved({ from: values.from, to: values.from }, 1)
        return
      }
      const range = { from: values.from, to: values.to }
      const { count } = await saveAssignments(accessToken, {
        ...range,
        employeeId: values.target === 'employee' ? values.employeeId : undefined,
        departmentId: values.target === 'department' ? values.departmentId : undefined,
        shiftId: values.shiftId,
        locationId: values.locationId,
        weekdaysOnly: values.weekdaysOnly,
      })
      onSaved(range, count)
    } catch (failure) {
      setError(await assignmentError(failure, 'Không thể lưu lịch phân ca. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={assignment ? "Sửa lượt phân ca" : "Phân ca làm việc"} okText={assignment ? "Lưu thay đổi" : "Lưu phân ca"} cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving} cancelButtonProps={{ disabled: saving }}
      onOk={() => form.submit()} onCancel={() => { if (!submitting.current) onCancel() }}>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      <Form name="shiftAssignmentEntry" form={form} layout="vertical" disabled={saving} onFinish={submit}
        initialValues={assignment
          ? { from: assignment.workDate, shiftId: assignment.shiftId, locationId: assignment.locationId }
          : { target: 'employee', from: firstDate, to: firstDate, weekdaysOnly: false }}>
        {assignment ? <Form.Item label="Nhân viên">
          <span>{assignment.employeeCode} · {assignment.employeeName}</span>
        </Form.Item> : <>
          <Form.Item name="target" label="Đối tượng phân ca">
            <Radio.Group options={[{ label: 'Một nhân viên', value: 'employee' }, { label: 'Cả phòng ban', value: 'department' }]} />
          </Form.Item>
          {target === 'employee'
            ? <Form.Item name="employeeId" label="Nhân viên" preserve={false} rules={[{ required: true, message: 'Chọn nhân viên.' }]}>
                <EmployeePicker accessToken={accessToken} />
              </Form.Item>
            : <Form.Item name="departmentId" label="Phòng ban" preserve={false} rules={[{ required: true, message: 'Chọn phòng ban.' }]}>
                <Select aria-label="Phòng ban" placeholder="Chọn phòng ban"
                  options={options.departments.map(({ id, name }) => ({ value: id, label: name }))} />
              </Form.Item>}
        </>}
        <div className="employee-form-fields">
          <Form.Item name="from" label={assignment ? "Ngày làm" : "Từ ngày"} rules={[{ required: true, message: 'Chọn ngày bắt đầu.' }]}>
            <Input type="date" />
          </Form.Item>
          {!assignment && <Form.Item name="to" label="Đến ngày" dependencies={['from']} rules={[
            { required: true, message: 'Chọn ngày kết thúc.' },
            ({ getFieldValue }) => ({ validator: (_, value) => !value || !getFieldValue('from') ||
              validAssignmentRange(getFieldValue('from'), value)
              ? Promise.resolve() : Promise.reject(new Error('Chọn khoảng ngày hợp lệ, tối đa 31 ngày.')) }),
          ]}>
            <Input type="date" />
          </Form.Item>}
          <Form.Item name="shiftId" label="Ca làm việc" rules={[{ required: true, message: 'Chọn ca làm việc.' }]}>
            <Select aria-label="Ca làm việc" placeholder="Chọn ca" options={options.shifts.map((item) => ({
              value: item.id, label: `${item.name} (${item.startTime.slice(0, 5)}–${item.endTime.slice(0, 5)})`,
            }))} />
          </Form.Item>
          <Form.Item name="locationId" label="Điểm chấm công" rules={[{ required: true, message: 'Chọn điểm chấm công.' }]}>
            <Select aria-label="Điểm chấm công" placeholder="Chọn điểm chấm công"
              options={options.locations.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
        </div>
        {!assignment && <Form.Item name="weekdaysOnly" valuePropName="checked">
          <Checkbox>Chỉ phân ca từ thứ Hai đến thứ Sáu</Checkbox>
        </Form.Item>}
      </Form>
    </Modal>
  )
}
