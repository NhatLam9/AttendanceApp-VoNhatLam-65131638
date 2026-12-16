import { useEffect, useState } from 'react'
import { Alert, Image, Spin } from 'antd'
import { ApiError } from './api'
import { loadExplanationEvidence } from './leaveRequests'

export default function ExplanationEvidence({ id, accessToken }: { id: number; accessToken: string }) {
  const [result, setResult] = useState<{ id: number; token: string; url?: string; message?: string }>()
  useEffect(() => {
    const controller = new AbortController()
    let url: string | undefined
    loadExplanationEvidence(accessToken, id, controller.signal).then(blob => {
      if (controller.signal.aborted) return
      if (!['image/jpeg', 'image/png'].includes(blob.type)) throw new Error('Invalid image')
      url = URL.createObjectURL(blob)
      setResult({ id, token: accessToken, url })
    }).catch((error: unknown) => {
      if (!controller.signal.aborted) setResult({ id, token: accessToken,
        message: error instanceof ApiError && error.status === 404
          ? 'Đơn cũ chưa có ảnh minh chứng.' : 'Không tải được ảnh minh chứng.' })
    })
    return () => {
      controller.abort()
      if (url) URL.revokeObjectURL(url)
    }
  }, [id, accessToken])
  if (result?.id !== id || result.token !== accessToken) return <Spin size="small" />
  if (result.message) return <Alert type="warning" showIcon title={result.message} />
  return <Image width={220} src={result.url} alt="Ảnh minh chứng giải trình" />
}
