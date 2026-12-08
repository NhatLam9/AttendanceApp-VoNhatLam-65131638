import { useRef, useState } from 'react'
import { Alert, Form, Input, Modal, Switch } from 'antd'
import { catalogEntryLabel, catalogError, employeeCatalogs, removeCatalogEntry, saveCatalogEntry, timeWithSeconds } from './catalog'
import type { CatalogEntry, CatalogInput, CatalogKind } from './catalog'
import { ShiftFields, WorkLocationFields } from './WorkConfigurationFields'

export type CatalogAction = { kind: 'create' } | { kind: 'edit' | 'remove'; entry: CatalogEntry }

type Props = {
  kind: CatalogKind
  accessToken: string
  action: CatalogAction
  onCancel: () => void
  onSaved: (code: string) => void
}

export default function CatalogEntryDialog({ kind, accessToken, action, onCancel, onSaved }: Props) {
  const [form] = Form.useForm<CatalogInput>()
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const submitting = useRef(false)
  const removing = action.kind === 'remove'
  const requestType = kind === 'request-types'
  const shift = kind === 'shifts'
  const location = kind === 'work-locations'
  const configuration = shift || location
  const usage = removing ? (action.entry.assignmentCount ?? action.entry.requestCount ?? action.entry.employeeCount ?? 0) : 0
  const inUse = usage > 0
  const existing = action.kind === 'create' ? undefined : action.entry
  const { label, noun } = employeeCatalogs[kind]
  const title = `${action.kind === 'create' ? 'Thêm' : removing ? 'Xóa' : 'Sửa'} ${noun}`
  const maxNameLength = shift ? 100 : 150

  async function submit(input?: CatalogInput) {
    if (submitting.current || inUse) return
    submitting.current = true
    setSaving(true)
    setError('')
    try {
      if (action.kind === 'remove') {
        await removeCatalogEntry(kind, accessToken, action.entry.id)
        onSaved(action.entry.code ?? action.entry.name)
      } else if (input) {
        const values = { ...input, code: input.code?.trim(), name: input.name.trim(),
          ...(requestType ? { deductLeave: input.deductLeave ?? false } : {}) }
        if (shift && values.startTime && values.endTime) {
          values.startTime = timeWithSeconds(values.startTime)
          values.endTime = timeWithSeconds(values.endTime)
        }
        await saveCatalogEntry(kind, accessToken, values, existing?.id)
        onSaved(values.code ?? values.name)
      }
    } catch (error) {
      setError(await catalogError(kind, error, 'Không thể lưu thay đổi. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={title} width={location && !removing ? 720 : undefined}
      okText={removing ? title : `Lưu ${noun}`} cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving}
      okButtonProps={{ danger: removing, disabled: inUse }}
      cancelButtonProps={{ disabled: saving }}
      onOk={() => { if (removing) void submit(); else form.submit() }}
      onCancel={() => { if (!submitting.current) onCancel() }}>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      {removing ? (
        <>
          <p><strong>{catalogEntryLabel(action.entry)}</strong></p>
          {inUse
            ? <Alert type="warning" showIcon title={requestType
              ? `Loại đơn đã được dùng trong ${usage} hồ sơ đơn từ và không thể xóa.`
              : configuration
                ? `${label} đã được dùng trong ${usage} lượt phân ca và không thể xóa.`
                : `${label} còn ${usage} nhân viên. Hãy đổi ${noun} của họ trước khi xóa.`} />
            : <p>{label} sẽ bị ẩn khỏi danh sách và không còn xuất hiện khi
                {requestType ? ' tạo đơn' : configuration ? ' phân ca' : ' nhập hồ sơ nhân viên'}.</p>}
        </>
      ) : (
        <Form form={form} layout="vertical" disabled={saving}
          initialValues={requestType ? { ...existing, deductLeave: existing?.deductLeave ?? false }
            : shift ? { lateGraceMin: 0, earlyLeaveGraceMin: 0, ...existing } : existing}
          onFinish={submit}>
          {!location && <Form.Item name="code" label={`Mã ${noun}`}
            rules={[{ required: true, whitespace: true, max: 30, message: `Nhập mã ${noun} tối đa 30 ký tự.` }]}>
            <Input maxLength={30} />
          </Form.Item>}
          <Form.Item name="name" label={`Tên ${noun}`}
            rules={[{ required: true, whitespace: true, max: maxNameLength,
              message: `Nhập tên ${noun} tối đa ${maxNameLength} ký tự.` }]}>
            <Input maxLength={maxNameLength} />
          </Form.Item>
          {requestType && (
            <Form.Item name="deductLeave" label="Trừ quỹ phép" valuePropName="checked">
              <Switch aria-label="Trừ quỹ phép" checkedChildren="Có" unCheckedChildren="Không" />
            </Form.Item>
          )}
          {shift && <ShiftFields />}
          {location && <WorkLocationFields form={form} saving={saving} />}
        </Form>
      )}
    </Modal>
  )
}
