import { DownloadOutlined } from '@ant-design/icons'
import { Alert, Button, Modal, Spin } from 'antd'
import { useEffect, useState } from 'react'
import { catalogError, getRequestTemplate } from './catalog'
import type { CatalogEntry } from './catalog'

export default function RequestTemplateDialog({ entry, accessToken, onClose }: {
  entry: CatalogEntry; accessToken: string; onClose: () => void
}) {
  const [attempt, setAttempt] = useState(0)
  const [result, setResult] = useState<{ attempt: number; token: string; url?: string; error?: string }>()
  const current = result?.token === accessToken && result.attempt === attempt ? result : undefined
  const fileCode = entry.code?.replace(/[^a-z0-9_-]/gi, '-') || String(entry.id)

  useEffect(() => {
    const controller = new AbortController()
    let url: string | undefined

    getRequestTemplate(accessToken, entry.id, controller.signal).then(blob => {
      if (controller.signal.aborted) return
      url = URL.createObjectURL(blob)
      setResult({ attempt, token: accessToken, url })
    }).catch(async (failure: unknown) => {
      const error = await catalogError('request-types', failure, 'Không tải được mẫu đơn PDF.')
      if (!controller.signal.aborted) setResult({ attempt, token: accessToken, error })
    })

    return () => {
      controller.abort()
      if (url) URL.revokeObjectURL(url)
    }
  }, [accessToken, entry.id, attempt])

  return <Modal open title={`Mẫu đơn · ${entry.name}`} width={860} onCancel={onClose}
    footer={[
      <Button key="close" onClick={onClose}>Đóng</Button>,
      <Button key="download" type="primary" icon={<DownloadOutlined />} disabled={!current?.url}
        href={current?.url} download={`mau-don-${fileCode.toLowerCase()}.pdf`}>Tải PDF mẫu đơn</Button>,
    ]}>
    {!current && <Spin tip="Đang tải mẫu đơn…"><div className="request-template-preview" /></Spin>}
    {current?.error && <Alert type="error" showIcon title={current.error}
      action={<Button size="small" onClick={() => setAttempt(value => value + 1)}>Thử lại</Button>} />}
    {current?.url && <iframe className="request-template-preview" src={current.url}
      title={`Mẫu đơn PDF · ${entry.name}`} />}
  </Modal>
}
