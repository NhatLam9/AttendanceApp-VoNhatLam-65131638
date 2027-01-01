import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { Alert, Avatar, Button, Card, ConfigProvider, Descriptions, Form, Input, Tag, Typography } from 'antd'
import AuditLogsPage from './AuditLogsPage'
import AdminNavigation from './AdminNavigation'
import LeaveManagement from './LeaveManagement'
import { loadDashboardPending } from './dashboardPending'
import type { PendingDashboard } from './dashboardPending'
import { LockOutlined, LogoutOutlined, ScheduleOutlined, UserOutlined } from '@ant-design/icons'
import { accountRoute, adminRouteHash, canOpenRoute, hasAdminAccess, readAdminRoute, routeForPermissions } from './adminRoute'
import type { AdminRoute } from './adminRoute'
import type { CatalogDetailKind } from './catalog'
import { ApiError } from './api'
import PasswordDialog from './PasswordDialog'
import { roleDisplayName } from './roleDisplayName'
import { getProfile, login, logout, refresh } from './auth'
import type { Credentials, Profile, Tokens } from './auth'

const AttendanceHistoryPage = lazy(() => import('./AttendanceHistoryPage'))
const LeaveRequestsPage = lazy(() => import('./LeaveRequestsPage'))
const EmployeesPage = lazy(() => import('./EmployeesPage'))
const CatalogPage = lazy(() => import('./CatalogPage'))
const ReportsPage = lazy(() => import('./ReportsPage'))
const AdminDashboard = lazy(() => import('./AdminDashboard'))
const WebPermissionsPage = lazy(() => import('./WebPermissionsPage'))
const ShiftAssignmentsPage = lazy(() => import('./ShiftAssignmentsPage'))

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

  const activeToken = session?.tokens.accessToken
  useEffect(() => {
    if (!activeToken) return
    let active = true
    const reloadProfile = () => {
      void getProfile(activeToken).then((profile) => {
        if (active) setSession((current) => current?.tokens.accessToken === activeToken
          ? { ...current, profile } : current)
      }).catch(() => undefined)
    }
    window.addEventListener('focus', reloadProfile)
    return () => {
      active = false
      window.removeEventListener('focus', reloadProfile)
    }
  }, [activeToken])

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
        .then(async (tokens) => createSession(await getProfile(tokens.accessToken), tokens))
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
      if (!hasAdminAccess(profile.permissions)) {
        await logout(tokens.refreshToken).catch(() => undefined)
        setError('Tài khoản này không có quyền truy cập Web Admin.')
        return
      }
      const requested = readAdminRoute()
      const dashboard = { section: 'dashboard' } as const
      const initialRoute = requested.section === 'account' && canOpenRoute(dashboard, profile.permissions) ? dashboard : requested
      navigate(routeForPermissions(initialRoute, profile.permissions), true)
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
          setError('Thông tin đăng nhập hoặc mật khẩu không đúng.')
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

  const permissions = session?.profile.permissions ?? []
  const current = routeForPermissions(route, permissions)
  const { section } = current
  const pageKey = adminRouteHash(current)

  const canReview = permissions.includes('leave.review') || permissions.includes('explanations.review')
  const [pendingAttempt, setPendingAttempt] = useState(0)
  const [pendingResult, setPendingResult] = useState<{ token: string; pending?: PendingDashboard }>()
  const pending = canReview && pendingResult?.token === activeToken ? pendingResult?.pending : undefined

  useEffect(() => {
    if (!activeToken || !canReview) return
    const controller = new AbortController()
    const load = () => {
      if (document.hidden) return
      loadDashboardPending(activeToken, controller.signal)
        .then((pending) => { if (!controller.signal.aborted) setPendingResult({ token: activeToken, pending }) })
        .catch(() => { if (!controller.signal.aborted) setPendingResult({ token: activeToken }) })
    }
    load()
    const timer = window.setInterval(load, 30_000)
    window.addEventListener('focus', load)
    return () => {
      controller.abort()
      window.clearInterval(timer)
      window.removeEventListener('focus', load)
    }
  }, [activeToken, canReview, pendingAttempt])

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
            <ScheduleOutlined aria-hidden="true" />
            <span>Quản lý chấm công</span>
          </div>
          {session && (
            <AdminNavigation section={section} permissions={permissions} pending={pending}
              disabled={busy} onNavigate={navigate} />
          )}
          {session && (
            <div className="portal-sidebar-footer">
              <ConfigProvider theme={{ token: {
                colorError: '#a92432', colorErrorHover: '#b52b3b', colorErrorActive: '#8e1e2b',
              } }}>
                <Button className="portal-sign-out" danger type="primary" block
                  icon={<LogoutOutlined aria-hidden="true" />} loading={busy} onClick={handleLogout}>
                  Đăng xuất
                </Button>
              </ConfigProvider>
            </div>
          )}
        </header>

        {session && section !== 'account' ? (
          <section className="employees-content" aria-labelledby="screen-title">
            {error && <Alert className="portal-alert" type="error" title={error} showIcon role="alert" />}
            {section === 'leave-requests' && permissions.includes('leave.manage') &&
              <LeaveManagement token={session.tokens.accessToken} />}
            <Suspense fallback={<p role="status">Đang tải trang…</p>}>
              {section === 'dashboard'
                ? <AdminDashboard accessToken={session.tokens.accessToken} permissions={permissions}
                    pending={pending} onNavigate={navigate} onRefreshPending={() => setPendingAttempt((value) => value + 1)} />
                : section === 'reports'
                ? <ReportsPage key={pageKey} accessToken={session.tokens.accessToken} openExport={current.export} />
                : section === 'permissions'
                ? <WebPermissionsPage accessToken={session.tokens.accessToken} />
                : section === 'assignments'
                ? <ShiftAssignmentsPage key={pageKey} accessToken={session.tokens.accessToken} initialFilters={current.filters}
                    canEdit={permissions.includes('assignments.manage')} openCreate={current.create} />
                : section === 'attendance-history'
                ? <AttendanceHistoryPage key={pageKey} openReport={current.report} accessToken={session.tokens.accessToken}
                    canExport={permissions.includes('attendance.export')} />
                : section === 'leave-requests' || section === 'explanations'
                ? <LeaveRequestsPage key={pageKey} accessToken={session.tokens.accessToken}
                    initialKeyword={current.keyword} employeeId={session.profile.employeeId} isHr={session.profile.role === 'HR'}
                    onReviewed={() => setPendingAttempt((value) => value + 1)}
                    canChooseDepartment={permissions.includes('departments.all')}
                    canReview={permissions.includes(section === 'explanations' ? 'explanations.review' : 'leave.review')} kind={section === 'explanations' ? 'explanation' : 'leave'} />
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
          <section className={session ? 'portal-content account-content' : 'portal-content'} aria-labelledby="screen-title">
            <Card className={session ? 'portal-card account-card' : 'portal-card'}>
              <Typography.Title id="screen-title" level={1}>
                {session ? 'Thông tin tài khoản' : 'Đăng nhập Web Admin'}
              </Typography.Title>

              {loginMessage && <Alert className="portal-alert" type="error" title={loginMessage} showIcon
                role={retrySeconds > 0 ? 'status' : 'alert'} />}

              {!session && passwordNotice && <Alert className="portal-alert" type="success" showIcon
                title={passwordNotice} closable onClose={() => setPasswordNotice('')} role="status" />}

              {session ? (
                <>
                  <div className="account-identity">
                    <Avatar size={52} icon={<UserOutlined />} className="account-avatar" />
                    <div>
                      <Typography.Title level={2}>{session.profile.fullName}</Typography.Title>
                      <Tag color="blue">{roleDisplayName(session.profile.role)}</Tag>
                    </div>
                  </div>
                  <Descriptions layout="vertical" column={{ xs: 1, sm: 2 }} bordered items={[
                    { key: 'code', label: 'Mã nhân viên', children: session.profile.employeeCode },
                    { key: 'department', label: 'Phòng ban', children: session.profile.departmentName ?? 'Chưa phân phòng ban' },
                    { key: 'position', label: 'Chức vụ', children: session.profile.positionName ?? 'Chưa có chức vụ' },
                    { key: 'user', label: 'Tên đăng nhập', children: session.profile.username },
                  ]} />
                  <div className="account-actions">
                    <ConfigProvider theme={{ token: { colorPrimary: '#1760b6' } }}>
                      <Button type="primary" icon={<LockOutlined />} onClick={() => setPasswordDialog(true)}>
                        Đổi mật khẩu
                      </Button>
                    </ConfigProvider>
                  </div>
                </>
              ) : (
                <Form<Credentials> layout="vertical" requiredMark={false} onFinish={handleLogin} disabled={busy}>
                  <Form.Item label="Tên đăng nhập hoặc email" name="username" rules={[
                    { required: true, whitespace: true, message: 'Nhập tên đăng nhập hoặc email.' },
                    { max: 150, message: 'Thông tin đăng nhập tối đa 150 ký tự.' },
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
