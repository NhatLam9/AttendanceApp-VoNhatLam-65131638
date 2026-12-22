import { useState } from 'react'
import { Alert, Button, Form, Input, Modal } from 'antd'
import { ApiError } from './api'
import { changePassword, requestPasswordReset, resetPassword } from './auth'
import type { PasswordValues } from './auth'

type Step = 'change' | 'forgot' | 'reset'
type Values = PasswordValues & { currentPassword: string; username: string; email: string; code: string }

const titles = { change: 'Đổi mật khẩu', forgot: 'Quên mật khẩu', reset: 'Đặt lại mật khẩu' }

export default function PasswordDialog({ accessToken, onClose, onChanged }: {
  accessToken?: string
  onClose: () => void
  onChanged: (emailQueued: boolean) => void
}) {
  const [step, setStep] = useState<Step>(accessToken ? 'change' : 'forgot')
  const [username, setUsername] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  async function submit(values: Values) {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      if (step === 'forgot') {
        await requestPasswordReset(values.username.trim(), values.email.trim())
        setUsername(values.username.trim())
        setStep('reset')
      } else {
        const passwords = { newPassword: values.newPassword, confirmPassword: values.confirmPassword }
        const result = step === 'change'
          ? await changePassword(accessToken!, { ...passwords, currentPassword: values.currentPassword })
          : await resetPassword({ ...passwords, username, code: values.code.trim() })
        onChanged(result.emailQueued)
      }
    } catch (failure) {
      if (failure instanceof ApiError) {
        const problem: { detail?: string; errors?: Record<string, string[]> } | null =
          await failure.response.json().catch(() => null)
        setError(problem?.detail ?? Object.values(problem?.errors ?? {}).flat()[0] ??
          (failure.status === 401 ? 'Phiên đã hết hạn. Vui lòng đăng nhập lại.' : 'Không thể xử lý yêu cầu lúc này.'))
      } else {
        setError('Không thể xử lý yêu cầu. Kiểm tra kết nối rồi thử lại.')
      }
    } finally {
      setBusy(false)
    }
  }

  return <Modal open title={titles[step]} onCancel={onClose} closable={!busy}
    mask={{ closable: !busy }} keyboard={!busy} footer={null}>
    {step === 'reset' && <Alert showIcon type="info"
      title="Nếu thông tin khớp với hồ sơ, mã sẽ được gửi đến email đã đăng ký." />}
    {error && <Alert type="error" showIcon title={error} role="alert" />}
    <Form<Values> key={step} layout="vertical" requiredMark={false}
      disabled={busy} onFinish={(values) => { void submit(values) }}>
      {step === 'forgot' && <>
        <Form.Item name="username" label="Tên đăng nhập"
          rules={[{ required: true, whitespace: true, max: 50, message: 'Nhập tên đăng nhập hợp lệ.' }]}>
          <Input autoComplete="username" />
        </Form.Item>
        <Form.Item name="email" label="Email đăng ký"
          rules={[{ required: true, type: 'email', max: 150, message: 'Nhập email đăng ký hợp lệ.' }]}>
          <Input autoComplete="email" />
        </Form.Item>
      </>}
      {step === 'change' && <Form.Item name="currentPassword" label="Mật khẩu hiện tại" rules={[{ required: true, max: 128 }]}>
        <Input.Password autoComplete="current-password" />
      </Form.Item>}
      {step === 'reset' && <Form.Item name="code" label="Mã đặt lại" rules={[
        { required: true, message: 'Nhập mã từ email.' },
        { pattern: /^[a-f0-9]{64}$/i, transform: (value: string) => value.trim(), message: 'Mã đặt lại gồm 64 ký tự.' },
      ]}>
        <Input autoComplete="one-time-code" />
      </Form.Item>}
      {step !== 'forgot' && <>
        <Form.Item name="newPassword" label="Mật khẩu mới" rules={[
          { required: true, whitespace: true, min: 8, max: 128, message: 'Mật khẩu mới phải có từ 8 đến 128 ký tự.' },
        ]}>
          <Input.Password autoComplete="new-password" />
        </Form.Item>
        <Form.Item name="confirmPassword" label="Xác nhận mật khẩu mới" dependencies={['newPassword']} rules={[
          { required: true, message: 'Xác nhận mật khẩu mới.' },
          ({ getFieldValue }) => ({
            validator: (_, value) => value === getFieldValue('newPassword')
              ? Promise.resolve() : Promise.reject(new Error('Xác nhận mật khẩu không khớp.')),
          }),
        ]}>
          <Input.Password autoComplete="new-password" />
        </Form.Item>
      </>}
      <Button type="primary" htmlType="submit" block loading={busy}>{step === 'forgot' ? 'Gửi mã' : 'Lưu mật khẩu'}</Button>
      {step === 'reset' && <Button type="link" block onClick={() => { setError(''); setStep('forgot') }}>Yêu cầu mã mới</Button>}
    </Form>
  </Modal>
}
