import { roleDisplayName } from './roleDisplayName'
import { useEffect, useState } from 'react'
import { Alert, Button, Card, Checkbox, Form, Input, Modal, Select, Space, Table, Typography } from 'antd'
import { ApiError, request } from './api'

type Role = { id: number; code: string; name: string; editable: boolean; permissions: string[] }
type Grant = { key: string; function: string; action: string; adminOnly: boolean; requires: string | null }
type Catalog = { roles: Role[]; grants: Grant[] }

async function failureMessage(error: unknown, fallback: string) {
  if (error instanceof ApiError) {
    const body = await error.response.json().catch(() => undefined) as { detail?: string } | undefined
    return body?.detail ?? fallback
  }
  return fallback
}

export default function WebPermissionsPage({ accessToken }: { accessToken: string }) {
  const [catalog, setCatalog] = useState<Catalog>()
  const [selectedId, setSelectedId] = useState<number>()
  const [selected, setSelected] = useState<string[]>([])
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [busy, setBusy] = useState(false)
  const [loading, setLoading] = useState(true)
  const [creating, setCreating] = useState(false)
  const [attempt, setAttempt] = useState(0)
  const [form] = Form.useForm<{ code: string; name: string }>()
  const role = catalog?.roles.find(({ id }) => id === selectedId)
  const headers = { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' }

  useEffect(() => {
    const controller = new AbortController()
    request('admin/permissions', { headers: { Authorization: `Bearer ${accessToken}` }, signal: controller.signal })
      .then((response) => response.json() as Promise<Catalog>)
      .then((data) => { if (!controller.signal.aborted) setCatalog(data) })
      .catch(() => { if (!controller.signal.aborted) setError('Không tải được vai trò và quyền.') })
      .finally(() => { if (!controller.signal.aborted) setLoading(false) })
    return () => controller.abort()
  }, [accessToken, attempt])

  function selectRole(id: number) {
    setSelectedId(id)
    setSelected(catalog?.roles.find((role) => role.id === id)?.permissions ?? [])
    setError('')
    setNotice('')
  }

  function changeGrant(grant: Grant, checked: boolean) {
    setSelected((current) => {
      if (checked) return [...new Set([...current, grant.key, ...(grant.requires ? [grant.requires] : [])])]
      return current.filter((key) => key !== grant.key && !catalog?.grants.some((item) =>
        item.key === key && item.requires === grant.key))
    })
  }

  async function save() {
    if (!role?.editable || busy) return
    setBusy(true)
    setError('')
    setNotice('')
    try {
      await request(`admin/permissions/roles/${role.id}`, {
        method: 'PUT', headers, body: JSON.stringify({ permissions: selected }),
      })
      setCatalog((current) => current && ({
        ...current, roles: current.roles.map((item) => item.id === role.id ? { ...item, permissions: selected } : item),
      }))
      setNotice('Đã lưu quyền của vai trò.')
    } catch (failure) {
      setError(await failureMessage(failure, 'Không lưu được quyền của vai trò.'))
    } finally {
      setBusy(false)
    }
  }

  async function create(values: { code: string; name: string }) {
    if (busy) return
    setBusy(true)
    setError('')
    setNotice('')
    try {
      const response = await request('admin/permissions/roles', {
        method: 'POST', headers, body: JSON.stringify({ code: values.code.trim(), name: values.name.trim() }),
      })
      const { id } = await response.json() as { id: number }
      setSelectedId(id)
      setSelected([])
      setCreating(false)
      form.resetFields()
      setLoading(true)
      setAttempt((value) => value + 1)
      setNotice('Đã tạo vai trò. Chọn quyền, sau đó gán vai trò tại mục Nhân sự.')
    } catch (failure) {
      setError(await failureMessage(failure, 'Không tạo được vai trò.'))
    } finally {
      setBusy(false)
    }
  }

  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Title id="screen-title" level={2}>Phân quyền theo vai trò</Typography.Title>
    <Card>
      <Space wrap>
        <Select aria-label="Vai trò" placeholder="Chọn vai trò" style={{ minWidth: 240 }}
          loading={loading} disabled={busy} value={selectedId}
          options={catalog?.roles.map(({ id, name, code }) => ({ value: id, label: `${roleDisplayName(code, name)} · ${code}` }))}
          onChange={selectRole} />
        <Button onClick={() => { setError(''); setCreating(true) }}>Thêm vai trò</Button>
        <Button type="primary" loading={busy && !creating} disabled={!role?.editable || loading} onClick={() => void save()}>
          Lưu quyền
        </Button>
      </Space>
    </Card>
    {error && !creating && <Alert type="error" showIcon title={error}
      action={!catalog && <Button onClick={() => { setLoading(true); setAttempt((value) => value + 1) }}>Tải lại</Button>} />}
    {notice && <Alert type="success" showIcon title={notice} />}
    {role && !role.editable && <Alert type="info" showIcon title="Quản trị hệ thống giữ toàn bộ quyền để quản lý hệ thống." />}
    {role && <Table rowKey="key" pagination={false} size="middle" dataSource={catalog?.grants}
      columns={[
        { title: 'Chức năng', dataIndex: 'function' },
        { title: 'Thao tác', dataIndex: 'action' },
        { title: 'Được cấp', render: (_, grant: Grant) => <Checkbox
          aria-label={`${grant.function} · ${grant.action}`} checked={selected.includes(grant.key)}
          disabled={busy || !role.editable || grant.adminOnly} onChange={(event) => changeGrant(grant, event.target.checked)} /> },
      ]} />}
    <Modal open={creating} title="Thêm vai trò" okText="Tạo vai trò" cancelText="Hủy"
      confirmLoading={busy} onOk={() => form.submit()} onCancel={() => { if (!busy) setCreating(false) }}>
      <Form form={form} layout="vertical" onFinish={create}>
        <Form.Item name="code" label="Mã vai trò"
          rules={[{ required: true, pattern: /^[A-Za-z][A-Za-z0-9_]{0,29}$/, message: 'Dùng chữ cái, chữ số hoặc dấu gạch dưới. Mã bắt đầu bằng chữ cái.' }]}>
          <Input maxLength={30} />
        </Form.Item>
        <Form.Item name="name" label="Tên vai trò" rules={[{ required: true, whitespace: true }]}>
          <Input maxLength={100} />
        </Form.Item>
      </Form>
      {error && <Alert type="error" showIcon title={error} />}
    </Modal>
  </Space>
}
