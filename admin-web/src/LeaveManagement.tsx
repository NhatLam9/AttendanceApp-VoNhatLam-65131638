import { useEffect, useState } from 'react'
import { Alert, Button, Form, Input, InputNumber, Modal, Select, Space } from 'antd'
import { ApiError, request } from './api'

type Employee = { id: number; code: string; name: string }
type Quota = { year: number; allocated: boolean; grants: number[] }
type GrantForm = { year: number; month: number; grantedDays: number }
type DirectForm = { fromDate: string; toDate: string; reason: string }

const endpoint = 'admin/leave-management'

function authorize(token: string) {
  return { Authorization: `Bearer ${token}` }
}

function localDate() {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Ho_Chi_Minh', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts()
  const part = (name: string) => parts.find((entry) => entry.type === name)?.value
  return `${part('year')}-${part('month')}-${part('day')}`
}

async function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    const body = await error.response.json().catch(() => null)
    if (body?.detail) return body.detail as string
    if (error.status === 403) return 'Bạn không có quyền thao tác với nhân viên này.'
  }
  return 'Không thể xử lý yêu cầu. Vui lòng thử lại.'
}

export default function LeaveManagement({ token }: { token: string }) {
  const [mode, setMode] = useState<'quota' | 'direct'>()
  const [notice, setNotice] = useState('')
  return <>
    <Space wrap style={{ marginBlockEnd: 12 }}>
      <Button onClick={() => { setNotice(''); setMode('quota') }}>Cấp quỹ phép theo tháng</Button>
      <Button onClick={() => { setNotice(''); setMode('direct') }}>Cho nghỉ trực tiếp</Button>
    </Space>
    {notice && <Alert type="success" showIcon title={notice} role="status" />}
    {mode && <LeaveManagementDialog token={token} mode={mode} onClose={() => setMode(undefined)}
      onSaved={(message) => { setMode(undefined); setNotice(message) }} />}
  </>
}

function LeaveManagementDialog({ mode, token, onClose, onSaved }: {
  mode: 'quota' | 'direct'; token: string; onClose: () => void; onSaved: (notice: string) => void
}) {
  const [grantForm] = Form.useForm<GrantForm>()
  const [directForm] = Form.useForm<DirectForm>()
  const [today] = useState(localDate)
  const year = Form.useWatch('year', grantForm)
  const month = Form.useWatch('month', grantForm)
  const [employee, setEmployee] = useState<number>()
  const [keyword, setKeyword] = useState('')
  const [employees, setEmployees] = useState<Employee[]>([])
  const [loadingEmployees, setLoadingEmployees] = useState(false)
  const [quota, setQuota] = useState<{ employee: number; value: Quota }>()
  const [quotaError, setQuotaError] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const selectedQuota = quota?.employee === employee && quota?.value.year === year ? quota?.value : undefined
  const isQuota = mode === 'quota'

  useEffect(() => {
    const controller = new AbortController()
    const timer = window.setTimeout(async () => {
      setLoadingEmployees(true)
      try {
        const response = await request(`${endpoint}/employees?${new URLSearchParams({ keyword: keyword.trim() })}`, {
          headers: authorize(token), signal: controller.signal,
        })
        const rows: Employee[] = await response.json()
        if (!controller.signal.aborted) setEmployees(rows)
      } catch {
        if (!controller.signal.aborted) setEmployees([])
      } finally {
        if (!controller.signal.aborted) setLoadingEmployees(false)
      }
    }, 200)
    return () => {
      controller.abort()
      window.clearTimeout(timer)
    }
  }, [token, keyword])

  useEffect(() => {
    if (!isQuota || employee === undefined || !year) return
    const controller = new AbortController()
    void request(`${endpoint}/${employee}/quota?year=${year}`, {
      headers: authorize(token), signal: controller.signal,
    }).then(async (response) => {
      const value: Quota = await response.json()
      if (!controller.signal.aborted) setQuota({ employee, value })
    }).catch(async (failure: unknown) => {
      const message = await errorMessage(failure)
      if (!controller.signal.aborted) setQuotaError(message)
    })
    return () => controller.abort()
  }, [token, employee, year, isQuota])

  useEffect(() => {
    grantForm.setFieldValue('grantedDays', selectedQuota && month ? selectedQuota.grants[month - 1] : undefined)
  }, [grantForm, selectedQuota, month])

  async function save(input: GrantForm | DirectForm) {
    if (employee === undefined || saving || (isQuota && !selectedQuota)) return
    setSaving(true)
    setError('')
    try {
      const response = await request(`${endpoint}/${employee}/${isQuota ? 'quota' : 'approved-leave'}`, {
        method: isQuota ? 'PUT' : 'POST',
        headers: { ...authorize(token), 'Content-Type': 'application/json' },
        body: JSON.stringify(input),
      })
      onSaved(isQuota ? 'Đã cập nhật quỹ phép theo tháng.' : `Đã ghi nhận nghỉ phép theo đơn ${(await response.json()).requestCode}.`)
    } catch (failure) {
      setError(await errorMessage(failure))
    } finally {
      setSaving(false)
    }
  }

  return <Modal open title={isQuota ? 'Cấp quỹ phép theo tháng' : 'Cho nghỉ trực tiếp'}
    okText={isQuota ? 'Lưu quỹ phép' : 'Xác nhận cho nghỉ'} cancelText="Hủy"
    onCancel={onClose} onOk={() => isQuota ? grantForm.submit() : directForm.submit()}
    okButtonProps={{ disabled: employee === undefined || (isQuota && !selectedQuota) }} confirmLoading={saving}
    cancelButtonProps={{ disabled: saving }} mask={{ closable: !saving }}
    closable={!saving} keyboard={!saving}>
    <Select<number> showSearch filterOption={false} onSearch={setKeyword} onChange={(id) => {
      setEmployee(id)
      setQuotaError('')
      setError('')
    }} value={employee} style={{ width: '100%', marginBottom: 16 }} disabled={saving}
      aria-label="Nhân viên" placeholder="Nhập mã hoặc tên nhân viên" loading={loadingEmployees}
      options={employees.map(({ id, code, name }) => ({ value: id, label: `${code} · ${name}` }))} />
    {isQuota ? <Form<GrantForm> form={grantForm} layout="vertical" onFinish={save} disabled={saving}
      initialValues={{ year: Number(today.slice(0, 4)), month: Number(today.slice(5, 7)) }}>
      <Space align="start" wrap>
        <Form.Item name="year" label="Năm" rules={[{ required: true }]}>
          <InputNumber min={1} max={9999} precision={0} onChange={() => setQuotaError('')} />
        </Form.Item>
        <Form.Item name="month" label="Tháng" rules={[{ required: true }]}>
          <Select style={{ width: 90 }} options={Array.from({ length: 12 }, (_, index) =>
            ({ label: index + 1, value: index + 1 }))} />
        </Form.Item>
      </Space>
      <Form.Item name="grantedDays" label="Số ngày cấp cho tháng" rules={[{ required: true }]}>
        <InputNumber min={0} max={366} step={0.5} precision={1} disabled={!selectedQuota} />
      </Form.Item>
      {selectedQuota && <p>Quỹ đã cấp trong năm: {selectedQuota.grants.reduce((total, days) => total + days, 0)} ngày.</p>}
    </Form> : <Form<DirectForm> form={directForm} layout="vertical" onFinish={save} disabled={saving}
      initialValues={{ fromDate: today, toDate: today }}>
      <Form.Item name="fromDate" label="Từ ngày" rules={[{ required: true }]}><Input type="date" /></Form.Item>
      <Form.Item name="toDate" label="Đến ngày" rules={[{ required: true }]}><Input type="date" /></Form.Item>
      <Form.Item name="reason" label="Lý do" rules={[{ required: true, whitespace: true, max: 500 }]}>
        <Input.TextArea maxLength={500} />
      </Form.Item>
    </Form>}
    {(error || quotaError) && <Alert type="error" showIcon title={error || quotaError} role="alert" />}
  </Modal>
}
