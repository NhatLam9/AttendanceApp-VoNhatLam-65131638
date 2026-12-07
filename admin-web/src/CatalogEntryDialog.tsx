import { useRef, useState } from 'react'
import { Alert, Form, Input, Modal, Switch } from 'antd'
import { catalogError, employeeCatalogs, removeCatalogEntry, saveCatalogEntry } from './catalog'
import type { CatalogEntry, CatalogInput, CatalogKind } from './catalog'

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
  const usage = removing ? (action.entry.requestCount ?? action.entry.employeeCount ?? 0) : 0
  const inUse = usage > 0
  const existing = action.kind === 'create' ? undefined : action.entry
  const { label, noun } = employeeCatalogs[kind]
  const title = `${action.kind === 'create' ? 'Thêm' : removing ? 'Xóa' : 'Sửa'} ${noun}`

  async function submit(input?: CatalogInput) {
    if (submitting.current || inUse) return
    submitting.current = true
    setSaving(true)
    setError('')
    try {
      if (action.kind === 'remove') {
        await removeCatalogEntry(kind, accessToken, action.entry.id)
        onSaved(action.entry.code)
      } else if (input) {
        const values = { code: input.code.trim(), name: input.name.trim(),
          ...(requestType ? { deductLeave: input.deductLeave ?? false } : {}) }
        await saveCatalogEntry(kind, accessToken, values, existing?.id)
        onSaved(values.code)
      }
    } catch (error) {
      setError(await catalogError(kind, error, 'Không thể lưu thay đổi. Vui lòng thử lại.'))
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal open title={title} okText={removing ? title : `Lưu ${noun}`} cancelText="Hủy"
      confirmLoading={saving} closable={!saving} keyboard={!saving}
      okButtonProps={{ danger: removing, disabled: inUse }}
      cancelButtonProps={{ disabled: saving }}
      onOk={() => { if (removing) void submit(); else form.submit() }}
      onCancel={() => { if (!submitting.current) onCancel() }}>
      {error && <Alert className="portal-alert" type="error" showIcon role="alert" title={error} />}
      {removing ? (
        <>
          <p><strong>{action.entry.name}</strong> · {action.entry.code}</p>
          {inUse
            ? <Alert type="warning" showIcon title={requestType
              ? `Loại đơn đã được dùng trong ${usage} hồ sơ đơn từ và không thể xóa.`
              : `${label} còn ${usage} nhân viên. Hãy đổi ${noun} của họ trước khi xóa.`} />
            : <p>{label} sẽ bị ẩn khỏi danh sách và không còn xuất hiện khi {requestType ? 'tạo đơn' : 'nhập hồ sơ nhân viên'}.</p>}
        </>
      ) : (
        <Form form={form} layout="vertical" disabled={saving}
          initialValues={requestType ? { ...existing, deductLeave: existing?.deductLeave ?? false } : existing}
          onFinish={submit}>
          <Form.Item name="code" label={`Mã ${noun}`}
            rules={[{ required: true, whitespace: true, max: 30, message: `Nhập mã ${noun} tối đa 30 ký tự.` }]}>
            <Input maxLength={30} />
          </Form.Item>
          <Form.Item name="name" label={`Tên ${noun}`}
            rules={[{ required: true, whitespace: true, max: 150, message: `Nhập tên ${noun} tối đa 150 ký tự.` }]}>
            <Input maxLength={150} />
          </Form.Item>
          {requestType && (
            <Form.Item name="deductLeave" label="Trừ quỹ phép" valuePropName="checked">
              <Switch aria-label="Trừ quỹ phép" checkedChildren="Có" unCheckedChildren="Không" />
            </Form.Item>
          )}
        </Form>
      )}
    </Modal>
  )
}
