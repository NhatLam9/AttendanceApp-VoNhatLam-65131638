import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, Descriptions, Form, Input, Tag, Typography } from 'antd'
import { ApiError } from './api'
import { getProfile, login, logout, refresh } from './auth'
import type { Credentials, Profile, Tokens } from './auth'

const EmployeesPage = lazy(() => import('./EmployeesPage'))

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
  const [section, setSection] = useState<'account' | 'employees'>('account')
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
      setSection('account')
      setSession(createSession(profile, tokens, issuedAt))
    } catch (e) {
      if (tokens) await logout(tokens.refreshToken).catch(() => undefined)
      setError(e instanceof ApiError && e.status === 401 && !tokens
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
      setSection('account')
    } catch {
      setSession(current)
      setError('Không thể đăng xuất. Vui lòng thử lại.')
    } finally {
      signingOut.current = false
      setBusy(false)
    }
  }

  const canViewEmployees = session?.profile.role.toUpperCase() === 'ADMIN'
  const showEmployees = canViewEmployees && section === 'employees' && session !== null

  return (
    <main className="portal-shell">
      <header className="portal-header">
        <span>Quản lý chấm công</span>
        {canViewEmployees && (
          <nav className="portal-nav" aria-label="Điều hướng quản trị">
            <Button type={showEmployees ? 'text' : 'primary'} aria-current={showEmployees ? undefined : 'page'}
              disabled={busy} onClick={() => setSection('account')}>Tài khoản</Button>
            <Button type={showEmployees ? 'primary' : 'text'} aria-current={showEmployees ? 'page' : undefined}
              disabled={busy} onClick={() => setSection('employees')}>Nhân sự</Button>
          </nav>
        )}
        {session && <Button className="portal-sign-out" loading={busy} onClick={handleLogout}>Đăng xuất</Button>}
      </header>
      {showEmployees ? (
        <section className="employees-content" aria-labelledby="screen-title">
          {error && <Alert className="portal-alert" type="error" title={error} showIcon role="alert" />}
          <Suspense fallback={<p role="status">Đang tải trang Nhân sự…</p>}>
            <EmployeesPage accessToken={session.tokens.accessToken} />
          </Suspense>
        </section>
      ) : (
        <section className="portal-content" aria-labelledby="screen-title">
          <Card className="portal-card">
            <Typography.Title id="screen-title" level={1}>
              {session ? 'Thông tin tài khoản' : 'Đăng nhập Web Admin'}
            </Typography.Title>

            {error && <Alert className="portal-alert" type="error" title={error} showIcon role="alert" />}

            {session ? (
                <Descriptions column={1} bordered items={[
                  { key: 'user', label: 'Tên đăng nhập', children: session.profile.username },
                  { key: 'role', label: 'Vai trò', children: <Tag color="green">{roles.get(session.profile.role.toUpperCase())}</Tag> },
                ]} />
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
      )}
    </main>
  )
}
