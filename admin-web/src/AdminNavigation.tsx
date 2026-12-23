import { useState } from 'react'
import { Badge, ConfigProvider, Menu } from 'antd'
import type { MenuProps } from 'antd'
import type { PendingDashboard } from './dashboardPending'
import {
  AuditOutlined, BarChartOutlined, CalendarOutlined, ClockCircleOutlined, DashboardOutlined,
  FileSearchOutlined, FileTextOutlined, FolderOutlined, FormOutlined, HistoryOutlined, SafetyCertificateOutlined,
  SettingOutlined, TeamOutlined, UserOutlined,
} from '@ant-design/icons'
import { accountRoute, canOpenRoute } from './adminRoute'
import type { AdminRoute } from './adminRoute'

type Link = { route: AdminRoute; label: string; icon: typeof UserOutlined }
type Group = { key: string; label: string; icon: typeof UserOutlined; links: Link[] }

function isGroup(item: Link | Group): item is Group {
  return 'links' in item
}

const navigation: (Link | Group)[] = [
  { route: { section: 'dashboard' }, label: 'Tổng quan', icon: DashboardOutlined },
  { key: 'people', label: 'Nhân sự', icon: TeamOutlined, links: [
    { route: { section: 'employees' }, label: 'Nhân viên & tài khoản', icon: UserOutlined },
  ] },
  { key: 'attendance', label: 'Chấm công', icon: ClockCircleOutlined, links: [
    { route: { section: 'assignments' }, label: 'Phân ca', icon: CalendarOutlined },
    { route: { section: 'attendance-history' }, label: 'Lịch sử chấm công', icon: HistoryOutlined },
  ] },
  { key: 'requests', label: 'Đơn từ', icon: FormOutlined, links: [
    { route: { section: 'leave-requests' }, label: 'Nghỉ phép', icon: FileTextOutlined },
    { route: { section: 'explanations' }, label: 'Giải trình', icon: FileSearchOutlined },
  ] },
  { route: { section: 'reports' }, label: 'Báo cáo', icon: BarChartOutlined },
  { key: 'system', label: 'Hệ thống', icon: SettingOutlined, links: [
    { route: accountRoute, label: 'Tài khoản', icon: UserOutlined },
    { route: { section: 'catalog', kind: 'departments' }, label: 'Danh mục', icon: FolderOutlined },
    { route: { section: 'permissions' }, label: 'Phân quyền', icon: SafetyCertificateOutlined },
    { route: { section: 'configuration', kind: 'shifts' }, label: 'Cấu hình', icon: SettingOutlined },
    { route: { section: 'audit-logs' }, label: 'Nhật ký hệ thống', icon: AuditOutlined },
  ] },
]

const links = navigation.flatMap((item) => isGroup(item) ? item.links : [item])

export default function AdminNavigation({ section, permissions, pending, disabled, onNavigate }: {
  section: AdminRoute['section']
  permissions: string[]
  pending?: Pick<PendingDashboard, 'total' | 'leaveCount' | 'explanationCount'>
  disabled: boolean
  onNavigate: (route: AdminRoute) => void
}) {
  const group = navigation.find((item): item is Group => isGroup(item) && item.links.some((link) => link.route.section === section))
  const [open, setOpen] = useState<{ section: AdminRoute['section']; key?: string }>()
  const openKey = open?.section === section ? open.key : group?.key
  function menuLabel(label: string, count?: number) {
    return count ? <span>{label}<Badge className="portal-pending-badge" count={count} size="small"
      title={`${label} · ${count} đơn chờ duyệt`} /></span> : label
  }

  function menuLink(link: Link) {
    const count = link.route.section === 'leave-requests' ? pending?.leaveCount
      : link.route.section === 'explanations' ? pending?.explanationCount : undefined
    return { key: link.route.section, label: menuLabel(link.label, count), icon: <link.icon />, disabled }
  }

  const items = navigation.flatMap<NonNullable<MenuProps['items']>[number]>((item) => {
    if (!isGroup(item)) return canOpenRoute(item.route, permissions) ? [menuLink(item)] : []
    const children = item.links.filter((link) => canOpenRoute(link.route, permissions)).map(menuLink)
    return children.length === 0 ? [] : [{
      key: item.key, icon: <item.icon />, disabled, children,
      label: menuLabel(item.label, item.key === 'requests' ? pending?.total : undefined),
    }]
  })

  return <nav className="portal-nav" aria-label="Điều hướng quản trị">
    <ConfigProvider theme={{ token: { fontSize: 16 }, components: { Menu: {
      itemHeight: 48,
      itemBorderRadius: 10,
      itemMarginInline: 0,
      itemMarginBlock: 4,
      iconSize: 20,
      iconMarginInlineEnd: 12,
      darkItemBg: 'transparent',
      darkSubMenuItemBg: 'transparent',
      darkItemColor: '#f7f9fc',
      darkItemHoverColor: '#fff',
      darkItemHoverBg: '#425268',
      darkItemSelectedColor: '#fff',
      darkItemSelectedBg: '#455770',
    } } }}>
      <Menu theme="dark" mode="inline" inlineIndent={18} items={items} selectedKeys={[section]}
        openKeys={openKey ? [openKey] : []}
        onOpenChange={(keys) => setOpen({ section, key: keys.find((key) => key !== openKey) })}
        onClick={({ key }) => {
          const link = links.find((item) => item.route.section === key)
          if (link && canOpenRoute(link.route, permissions)) onNavigate(link.route)
        }} />
    </ConfigProvider>
  </nav>
}
