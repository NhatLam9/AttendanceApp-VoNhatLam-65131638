import { useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, Descriptions, Form, Input, Tag, Typography } from 'antd'
import { AuthError, getProfile, login, logout, refresh } from './auth'
import type { Credentials, Profile, Tokens } from './auth'

const roles = new Map([
  ['ADMIN', 'Quản trị hệ thống'],
  ['HR', 'Nhân sự'],
  ['MANAGER', 'Quản lý phòng ban'],
])

type Session = { profile: Profile; tokens: Tokens; expiresAt: number }

function createSession(profile: Profile, tokens: Tokens, issuedAt = Date.now()): Session {
  return { profile, tokens, expiresAt: issuedAt + tokens.expiresIn * 1000 }
}

export default function App() {
  const [session, setSession] = useState<Session | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const signingOut = useRef(false)
  const refreshing = useRef<Promise<Session> | null>(null)

  useEffect(() => {
    if (!session || busy) return

    let active = true
    const leadTime = Math.min(60_000, session.tokens.expiresIn * 200)
    const timer = window.setTimeout(async () => {
      if (signingOut.current) return

      const running = refresh(session.tokens.refreshToken)
        .then((tokens) => createSession(session.profile, tokens))
      refreshing.current = running

      try {
        const next = await running
        if (active && !signingOut.current) setSession(next)
      } catch {
        if (active && !signingOut.current) {
          setSession(null)
          setError('Không thể làm mới phiên. Vui lòng đăng nhập lại.')
        }
      } finally {
        if (refreshing.current === running) refreshing.current = null
      }
    }, Math.max(0, session.expiresAt - Date.now() - leadTime))

    return () => {
      active = false
      window.clearTimeout(timer)
    }
  }, [session, busy])

  async function handleLogin(credentials: Credentials) {
    setBusy(true)
    setError('')
    let tokens: Tokens | undefined

    try {
      tokens = await login({ ...credentials, username: credentials.username.trim() })
      const issuedAt = Date.now()
      const profile = await getProfile(tokens.accessToken)
      if (!roles.has(profile.role.toUpperCase())) {
        await logout(tokens.refreshToken).catch(() => undefined)
        setError('Tài khoản này không có quyền truy cập Web Admin.')
        return
      }
      setSession(createSession(profile, tokens, issuedAt))
    } catch (e) {
      if (tokens) await logout(tokens.refreshToken).catch(() => undefined)
      setError(e instanceof AuthError && e.status === 401 && !tokens
        ? 'Tên đăng nhập hoặc mật khẩu không đúng.'
        : 'Không thể đăng nhập. Vui lòng kiểm tra kết nối và thử lại.')
    } finally {
      setBusy(false)
    }
  }

  async function handleLogout() {
    if (!session || signingOut.current) return

    signingOut.current = true
    setBusy(true)
    setError('')
    let current = session

    try {
      const pending = refreshing.current
      if (pending) current = await pending.catch(() => session)
      await logout(current.tokens.refreshToken)
      setSession(null)
    } catch {
      setSession(current)
      setError('Không thể đăng xuất. Vui lòng thử lại.')
    } finally {
      signingOut.current = false
      setBusy(false)
    }
  }

  return (
    <main className="portal-shell">
      <header className="portal-header">Quản lý chấm công</header>
      <section className="portal-content" aria-labelledby="screen-title">
        <Card className="portal-card">
          <Typography.Title id="screen-title" level={1}>
            {session ? 'Thông tin tài khoản' : 'Đăng nhập Web Admin'}
          </Typography.Title>

          {error && <Alert className="portal-alert" type="error" title={error} showIcon role="alert" />}

          {session ? (
            <>
              <Descriptions className="account-details" column={1} bordered items={[
                { key: 'user', label: 'Tên đăng nhập', children: session.profile.username },
                { key: 'role', label: 'Vai trò', children: <Tag color="green">{roles.get(session.profile.role.toUpperCase())}</Tag> },
              ]} />
              <Button size="large" loading={busy} onClick={handleLogout} block>Đăng xuất</Button>
            </>
          ) : (
            <Form<Credentials> layout="vertical" requiredMark={false} onFinish={handleLogin} disabled={busy}>
              <Form.Item label="Tên đăng nhập" name="username" rules={[
                { required: true, whitespace: true, message: 'Nhập tên đăng nhập.' },
                { max: 50, message: 'Tên đăng nhập tối đa 50 ký tự.' },
              ]}>
                <Input size="large" autoComplete="username" autoFocus />
              </Form.Item>
              <Form.Item label="Mật khẩu" name="password" rules={[
                { required: true, message: 'Nhập mật khẩu.' },
                { max: 128, message: 'Mật khẩu tối đa 128 ký tự.' },
              ]}>
                <Input.Password size="large" autoComplete="current-password" />
              </Form.Item>
              <Button size="large" type="primary" htmlType="submit" loading={busy} block>Đăng nhập</Button>
            </Form>
          )}
        </Card>
      </section>
    </main>
  )
}
