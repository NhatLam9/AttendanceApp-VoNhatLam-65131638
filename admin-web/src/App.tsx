import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, ConfigProvider, Descriptions, Form, Input, Tag, Typography } from 'antd'
import AuditLogsPage from './AuditLogsPage'
import {
  CalendarOutlined,
  FileTextOutlined,
  FileSearchOutlined,
  FolderOutlined,
  HistoryOutlined,
  LogoutOutlined,
  SettingOutlined,
  TeamOutlined,
  UserOutlined,
} from '@ant-design/icons'
import { accountRoute, adminRouteHash, canViewAuditLogs, readAdminRoute, routeForRole } from './adminRoute'
import type { AdminRoute } from './adminRoute'
import type { CatalogDetailKind } from './catalog'
import { ApiError } from './api'
import PasswordDialog from './PasswordDialog'
import { getProfile, login, logout, refresh } from './auth'
import type { Credentials, Profile, Tokens } from './auth'

const AttendanceHistoryPage = lazy(() => import('./AttendanceHistoryPage'))
const LeaveRequestsPage = lazy(() => import('./LeaveRequestsPage'))
const EmployeesPage = lazy(() => import('./EmployeesPage'))
const CatalogPage = lazy(() => import('./CatalogPage'))
const ShiftAssignmentsPage = lazy(() => import('./ShiftAssignmentsPage'))

const roles = new Map([
  ['ADMIN', 'Quản trị hệ thống'],
  ['HR', 'Nhân sự'],
  ['MANAGER', 'Quản lý phòng ban'],
])

type Session = { profile: Profile; tokens: Tokens; expiresAt: number }

function createSession(profile: Profile, tokens: Tokens, issuedAt = Date.now()): Session {
  return { profile, tokens, expiresAt: issuedAt + tokens.expiresIn * 1000 }
}

type LoginCooldown = { until: number; status: 423 | 429 }
const loginCooldownKey = 'attendance.admin.login-cooldown'

function storedLoginCooldown(): LoginCooldown | undefined {
  try {
    const value = JSON.parse(sessionStorage.getItem(loginCooldownKey) ?? 'null') as Partial<LoginCooldown> | null
    if (value && typeof value.until === 'number' && Number.isFinite(value.until) && value.until > Date.now() &&
      (value.status === 423 || value.status === 429)) {
      return { until: value.until, status: value.status }
    }
  } catch {
    // The UI can use the in-memory countdown when session storage is unavailable.
  }
}

export default function App() {
  const [session, setSession] = useState<Session | null>(null)
  const [route, setRoute] = useState(readAdminRoute)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [cooldown, setCooldown] = useState(storedLoginCooldown)
  const [now, setNow] = useState(Date.now)
  const retrySeconds = cooldown ? Math.max(0, Math.ceil((cooldown.until - now) / 1000)) : 0
  const loginMessage = retrySeconds > 0
    ? `${cooldown?.status === 423 ? 'Tài khoản tạm khóa đăng nhập.' : 'Quá nhiều yêu cầu đăng nhập.'} Hãy thử lại sau ${retrySeconds} giây.`
    : error
  const [passwordDialog, setPasswordDialog] = useState(false)
  const [passwordNotice, setPasswordNotice] = useState('')
  const signingOut = useRef(false)
  const refreshing = useRef<Promise<Session> | null>(null)

  useEffect(() => {
    function syncRoute() {
      const next = readAdminRoute()
      setRoute((current) => adminRouteHash(current) === adminRouteHash(next) ? current : next)
    }

    window.addEventListener('popstate', syncRoute)
    window.addEventListener('hashchange', syncRoute)
    return () => {
      window.removeEventListener('popstate', syncRoute)
      window.removeEventListener('hashchange', syncRoute)
    }
  }, [])

  function navigate(next: AdminRoute, replace = false) {
    const hash = adminRouteHash(next)
    if (window.location.hash === hash) return
    if (replace) window.history.replaceState(null, '', hash)
    else window.history.pushState(null, '', hash)
    setRoute(next)
  }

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

  useEffect(() => {
    if (!cooldown) return
    const timer = window.setInterval(() => {
      const current = Date.now()
      setNow(current)
      if (current >= cooldown.until) {
        setCooldown(undefined)
        try {
          sessionStorage.removeItem(loginCooldownKey)
        } catch {
          // No stored state is required for the countdown to finish.
        }
      }
    }, 1000)
    return () => window.clearInterval(timer)
  }, [cooldown])

  async function handleLogin(credentials: Credentials) {
    if (busy || (cooldown && Date.now() < cooldown.until)) return
    setBusy(true)
    setError('')
    setPasswordNotice('')
    let tokens: Tokens | undefined

    try {
      tokens = await login({ ...credentials, username: credentials.username.trim() })
      const issuedAt = Date.now()
      const profile = await getProfile(tokens.accessToken)
      const profileRole = profile.role.toUpperCase()
      if (!roles.has(profileRole)) {
        await logout(tokens.refreshToken).catch(() => undefined)
        setError('Tài khoản này không có quyền truy cập Web Admin.')
        return
      }
      navigate(routeForRole(readAdminRoute(), profileRole), true)
      setSession(createSession(profile, tokens, issuedAt))
    } catch (e) {
      if (tokens) await logout(tokens.refreshToken).catch(() => undefined)
      const loginError = !tokens && e instanceof ApiError ? e : undefined
      const status = loginError?.status
      const retryAfter = Number(loginError?.response.headers.get('Retry-After'))
      if ((status === 423 || status === 429) && Number.isSafeInteger(retryAfter) && retryAfter > 0) {
        const current = Date.now()
        const next: LoginCooldown = { until: current + retryAfter * 1000, status }
        setNow(current)
        setCooldown(next)
        try {
          sessionStorage.setItem(loginCooldownKey, JSON.stringify(next))
        } catch {
          // The current page still has the countdown in memory.
        }
        return
      }
      switch (loginError?.status) {
        case 401:
          setError('Tên đăng nhập hoặc mật khẩu không đúng.')
          break
        case 423:
          setError('Tài khoản đang bị khóa. Vui lòng liên hệ quản trị viên.')
          break
        case 429:
          setError('Quá nhiều yêu cầu đăng nhập. Hãy chờ một lúc rồi thử lại.')
          break
        default:
          setError('Không thể đăng nhập. Vui lòng kiểm tra kết nối và thử lại.')
      }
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
      navigate(accountRoute, true)
    } catch {
      setSession(current)
      setError('Không thể đăng xuất. Vui lòng thử lại.')
    } finally {
      signingOut.current = false
      setBusy(false)
    }
  }

  function passwordChanged(emailQueued: boolean) {
    setSession(null)
    setError('')
    setPasswordDialog(false)
    setPasswordNotice(emailQueued
      ? 'Đã cập nhật mật khẩu. Hãy đăng nhập lại.'
      : 'Đã cập nhật mật khẩu. Email thông báo chưa được xếp hàng. Hãy đăng nhập lại.')
    navigate(accountRoute, true)
  }

  function openCatalogDetails(kind: CatalogDetailKind, id: number) {
    if (kind === 'departments' || kind === 'positions') {
      navigate({ section: 'employees', filters: kind === 'departments' ? { departmentId: id } : { positionId: id } })
    } else {
      navigate({ section: 'assignments', filters: kind === 'shifts' ? { shiftId: id } : { locationId: id } })
    }
  }

  const role = session?.profile.role.toUpperCase()
  const canManage = role === 'ADMIN'
  const current = routeForRole(route, role)
  const { section } = current
  const pageKey = adminRouteHash(current)
  const showAssignments = section === 'assignments'

  const navBtn = (active: boolean) => ({
    type: (active ? 'primary' : 'text') as 'primary' | 'text',
    className: active ? 'portal-nav-btn portal-nav-btn--active' : 'portal-nav-btn',
  })

  return (
    <ConfigProvider
      theme={{
        token: {
          colorPrimary: '#465B84',
          borderRadius: 10,
          colorBgLayout: '#F8FAFC',
          colorBorderSecondary: '#E2E8F0',
          colorTextHeading: '#1F2D46',
        },
      }}
    >
      <main className={session ? 'portal-shell portal-shell--authed' : 'portal-shell'}>
        <header className="portal-header">
          <div className="portal-brand">
            <CalendarOutlined />
            <span>Quản lý chấm công</span>
          </div>
          {session && (
            <nav className="portal-nav" aria-label="Điều hướng quản trị">
              <Button
                {...navBtn(section === 'account')}
                icon={<UserOutlined />}
                aria-current={section === 'account' ? 'page' : undefined}
                disabled={busy}
                onClick={() => navigate(accountRoute)}
              >
                Tài khoản
              </Button>
              {canManage && <>
                <Button
                  {...navBtn(section === 'employees')}
                  icon={<TeamOutlined />}
                  aria-current={section === 'employees' ? 'page' : undefined}
                  disabled={busy}
                  onClick={() => { if (section !== 'employees') navigate({ section: 'employees' }) }}
                >
                  Nhân sự
                </Button>
                <Button
                  {...navBtn(section === 'catalog')}
                  icon={<FolderOutlined />}
                  aria-current={section === 'catalog' ? 'page' : undefined}
                  disabled={busy}
                  onClick={() => { if (section !== 'catalog') navigate({ section: 'catalog', kind: 'departments' }) }}
                >
                  Danh mục
                </Button>
                <Button
                  {...navBtn(section === 'configuration')}
                  icon={<SettingOutlined />}
                  aria-current={section === 'configuration' ? 'page' : undefined}
                  disabled={busy}
                  onClick={() => { if (section !== 'configuration') navigate({ section: 'configuration', kind: 'shifts' }) }}
                >
                  Cấu hình
                </Button>
              </>}
              <Button
                {...navBtn(showAssignments)}
                icon={<CalendarOutlined />}
                aria-current={showAssignments ? 'page' : undefined}
                disabled={busy}
                onClick={() => { if (section !== 'assignments') navigate({ section: 'assignments' }) }}
              >
                Phân ca
              </Button>
              <Button
                {...navBtn(section === 'attendance-history')}
                icon={<HistoryOutlined />}
                aria-current={section === 'attendance-history' ? 'page' : undefined}
                disabled={busy}
                onClick={() => navigate({ section: 'attendance-history' })}
              >
                Lịch sử ghi nhận
              </Button>
              <Button
                {...navBtn(section === 'leave-requests')}
                icon={<FileTextOutlined />}
                aria-current={section === 'leave-requests' ? 'page' : undefined}
                disabled={busy}
                onClick={() => navigate({ section: 'leave-requests' })}
              >
                Đơn nghỉ phép
              </Button>
              <Button
                {...navBtn(section === 'explanations')}
                icon={<FileSearchOutlined />}
                aria-current={section === 'explanations' ? 'page' : undefined}
                disabled={busy}
                onClick={() => navigate({ section: 'explanations' })}
              >
                Đơn giải trình
              </Button>
              {canViewAuditLogs(role) && <Button
                {...navBtn(section === 'audit-logs')}
                icon={<HistoryOutlined />}
                aria-current={section === 'audit-logs' ? 'page' : undefined}
                disabled={busy}
                onClick={() => navigate({ section: 'audit-logs' })}
              >
                Nhật ký
              </Button>}
            </nav>
          )}
          {session && (
            <Button
              className="portal-sign-out"
              icon={<LogoutOutlined />}
              loading={busy}
              onClick={handleLogout}
            >
              Đăng xuất
            </Button>
          )}
        </header>

        {session && section !== 'account' ? (
          <section className="employees-content" aria-labelledby="screen-title">
            {error && <Alert className="portal-alert" type="error" title={error} showIcon role="alert" />}
            <Suspense fallback={<p role="status">Đang tải trang…</p>}>
              {section === 'assignments'
                ? <ShiftAssignmentsPage key={pageKey} accessToken={session.tokens.accessToken} initialFilters={current.filters} />
                : section === 'attendance-history'
                ? <AttendanceHistoryPage accessToken={session.tokens.accessToken} />
                : section === 'leave-requests' || section === 'explanations'
                ? <LeaveRequestsPage key={section} accessToken={session.tokens.accessToken}
                    canChooseDepartment={canManage || role === 'HR'} kind={section === 'explanations' ? 'explanation' : 'leave'} />
                : section === 'audit-logs'
                ? <AuditLogsPage accessToken={session.tokens.accessToken} />
                : section === 'employees'
                ? <EmployeesPage key={pageKey} accessToken={session.tokens.accessToken} currentEmployeeId={session.profile.employeeId}
                    initialFilters={current.filters}
                    onSessionRevoked={() => { setSession(null); navigate(accountRoute, true) }} />
                : <CatalogPage accessToken={session.tokens.accessToken} route={current}
                    onNavigate={navigate} onDetails={openCatalogDetails} />}
            </Suspense>
          </section>
        ) : (
          <section className="portal-content" aria-labelledby="screen-title">
            <Card className="portal-card">
              <Typography.Title id="screen-title" level={1}>
                {session ? 'Thông tin tài khoản' : 'Đăng nhập Web Admin'}
              </Typography.Title>

              {loginMessage && <Alert className="portal-alert" type="error" title={loginMessage} showIcon
                role={retrySeconds > 0 ? 'status' : 'alert'} />}

              {!session && passwordNotice && <Alert className="portal-alert" type="success" showIcon
                title={passwordNotice} closable onClose={() => setPasswordNotice('')} role="status" />}

              {session ? (
                <>
                  <Descriptions column={1} bordered items={[
                    { key: 'name', label: 'Họ và tên', children: session.profile.fullName },
                    { key: 'code', label: 'Mã nhân viên', children: session.profile.employeeCode },
                    { key: 'department', label: 'Phòng ban', children: session.profile.departmentName ?? 'Chưa phân phòng ban' },
                    { key: 'position', label: 'Chức vụ', children: session.profile.positionName ?? 'Chưa có chức vụ' },
                    { key: 'user', label: 'Tên đăng nhập', children: session.profile.username },
                    { key: 'role', label: 'Vai trò', children: <Tag color="green">{roles.get(session.profile.role.toUpperCase())}</Tag> },
                  ]} />
                  <Button style={{ marginTop: 16 }} onClick={() => setPasswordDialog(true)}>Đổi mật khẩu</Button>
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
                  <Button size="large" type="primary" htmlType="submit" loading={busy} disabled={retrySeconds > 0} block>
                    Đăng nhập
                  </Button>
                  <Button type="link" block onClick={() => setPasswordDialog(true)}>Quên mật khẩu</Button>
                </Form>
              )}
            </Card>
          </section>
        )}
      </main>
      {passwordDialog && <PasswordDialog key={session?.profile.username ?? 'recovery'}
        accessToken={session?.tokens.accessToken} onClose={() => setPasswordDialog(false)} onChanged={passwordChanged} />}
    </ConfigProvider>
  )
}
