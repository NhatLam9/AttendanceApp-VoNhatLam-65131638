import { useEffect, useState } from 'react'
import { Alert, Modal, QRCode, Space, Spin, Typography } from 'antd'
import { ApiError, request } from './api'
import type { QrNoticeResult } from './catalog'

type QrResult = { name: string; code: string; validForSeconds: number }

export default function WorkLocationQrDialog({ id, name, token, noticeRequest, onClose }: {
  id: number; name: string; token: string; noticeRequest: Promise<QrNoticeResult>; onClose: () => void
}) {
  const [code, setCode] = useState('')
  const [error, setError] = useState('')
  const [notice, setNotice] = useState<QrNoticeResult>()

  useEffect(() => {
    let active = true
    void noticeRequest.then((result) => { if (active) setNotice(result) })
    return () => { active = false }
  }, [noticeRequest])

  useEffect(() => {
    const controller = new AbortController()
    const { signal } = controller
    let poll: number | undefined
    let expiration: number | undefined

    async function refresh() {
      const started = performance.now()
      try {
        const response = await request(`work-locations/${id}/qr`, {
          signal,
          headers: { Authorization: `Bearer ${token}` },
        })
        const { code, validForSeconds }: QrResult = await response.json()
        if (signal.aborted) return
        const remaining = validForSeconds * 1_000 - (performance.now() - started)
        if (remaining <= 0) throw new Error('Expired QR')
        window.clearTimeout(expiration)
        expiration = window.setTimeout(() => setCode(''), remaining)
        setCode(code)
        setError('')
        poll = window.setTimeout(refresh, Math.min(20_000, remaining / 2 + 5_000))
      } catch (failure: unknown) {
        if (signal.aborted) return
        setCode('')
        const status = failure instanceof ApiError ? failure.status : 0
        if (status === 401 || status === 403) {
          setError('Phiên đăng nhập không còn quyền phát QR. Vui lòng đăng nhập lại.')
        } else if (status === 404 || status === 409) {
          setError('Điểm chấm công không còn hiệu lực hoặc chưa có khóa phát QR.')
        } else {
          setError('Không tải được mã QR. Đang thử lại…')
          poll = window.setTimeout(refresh, 5_000)
        }
      }
    }

    void refresh()
    return () => {
      controller.abort()
      window.clearTimeout(poll)
      window.clearTimeout(expiration)
    }
  }, [id, token])

  return <Modal open title={`QR chấm công · ${name}`} onCancel={onClose} footer={null} width={432}>
    <Space orientation="vertical" align="center" style={{ display: 'flex', paddingBlock: 12 }}>
      {error ? <Alert type="error" title={error} showIcon />
        : code ? <QRCode value={code} size={280} bgColor="#fff" aria-label={`Mã QR chấm công tại ${name}`} />
        : <Spin />}
      <Typography.Text type="secondary">Quét bằng app Chấm công tại điểm này. Mã tự làm mới.</Typography.Text>
      {notice && ('error' in notice
        ? <Alert type="warning" showIcon title={notice.error} />
        : <Typography.Text type="secondary" role="status">
            {notice.queued > 0 ? `Đã xếp thông báo cho ${notice.queued} nhân viên.` : 'Không có nhân viên mới cần thông báo.'}
          </Typography.Text>)}
    </Space>
  </Modal>
}
