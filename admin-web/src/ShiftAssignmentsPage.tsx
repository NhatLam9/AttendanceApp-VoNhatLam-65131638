import { useEffect, useRef, useState } from 'react'
import { Alert, Button, Card, Checkbox, Dropdown, Form, Input, Modal, Segmented, Select, Space, Table, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import ShiftAssignmentDialog from './ShiftAssignmentDialog'
import { ShiftAssignmentRow } from './ShiftAssignmentQuickEdit'
import type { AssignmentQuickEditActions, ShiftAssignmentRowProps } from './ShiftAssignmentQuickEdit'
import ShiftAssignmentWeek from './ShiftAssignmentWeek'
import { addDays, assignmentError, currentDateRange, listAssignmentOptions, listAssignments, listAssignmentWeek,
  removeAssignment, todayInVietnam, validAssignmentRange, weekRange } from './shiftAssignments'
import type { Assignment, AssignmentDetailFilters, AssignmentFilters, AssignmentOptions, AssignmentPage, AssignmentQuery, DateRange } from './shiftAssignments'

function displayDate(date: string) {
  return date.split('-').reverse().join('/')
}

const columns: TableColumnsType<Assignment> = [
  { title: 'Ngày làm', dataIndex: 'workDate', width: 115, render: displayDate },
  { title: 'Mã NV', dataIndex: 'employeeCode', width: 110 },
  { title: 'Họ và tên', dataIndex: 'employeeName', width: 195 },
  { title: 'Phòng ban', dataIndex: 'departmentName', width: 165, render: (name: string | null) => name ?? '—' },
  { title: 'Ca làm việc', dataIndex: 'shiftName', width: 155 },
  { title: 'Giờ làm', key: 'time', width: 120, render: (_, row) => `${row.startTime.slice(0, 5)}–${row.endTime.slice(0, 5)}` },
  { title: 'Điểm chấm công', dataIndex: 'locationName' },
]

export default function ShiftAssignmentsPage({ accessToken, initialFilters, canEdit, openCreate }: { accessToken: string; canEdit: boolean; openCreate?: boolean; initialFilters?: AssignmentDetailFilters }) {
  const [form] = Form.useForm<AssignmentFilters>()
  const [initialValues] = useState<AssignmentFilters>(() => ({ ...currentDateRange('month'), ...initialFilters }))
  const [query, setQuery] = useState<AssignmentQuery>(() => ({ ...initialValues, page: 1, pageSize: 20 }))
  const [reload, setReload] = useState(0)
  const [view, setView] = useState<'list' | 'week'>('list')
  const [createDate, setCreateDate] = useState<string | undefined>(() => canEdit && openCreate ? todayInVietnam() : undefined)
  const [editTarget, setEditTarget] = useState<Assignment>()
  const [notice, setNotice] = useState('')
  const [selectedId, setSelectedId] = useState<number>()
  const [quickEditRow, setQuickEditRow] = useState<Assignment>()
  const [deleteTarget, setDeleteTarget] = useState<Assignment>()
  const [deleting, setDeleting] = useState(false)
  const [deleteError, setDeleteError] = useState('')
  const deletePending = useRef(false)
  const [optionResult, setOptionResult] = useState<{ token: string; reload: number; data?: AssignmentOptions; error?: string }>()
  const [result, setResult] = useState<{
    query: AssignmentQuery; token: string; reload: number; data?: AssignmentPage; error?: string
  }>()

  const loading = result?.query !== query || result.token !== accessToken || result.reload !== reload
  const listError = loading ? undefined : result.error
  const selected = loading ? undefined : result.data?.items.find((row) => row.id === selectedId)
  const options = optionResult?.data
  const optionError = optionResult?.token === accessToken && optionResult.reload === reload ? optionResult.error : undefined
  const canCreate = canEdit && Boolean(options?.shifts.length && options.locations.length)
  const error = listError || optionError

  useEffect(() => {
    const controller = new AbortController()
    listAssignmentOptions(accessToken, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setOptionResult({ data, token: accessToken, reload })
      })
      .catch(async (failure: unknown) => {
        const message = await assignmentError(failure, 'Không tải được các lựa chọn phân ca.')
        if (!controller.signal.aborted) setOptionResult({ error: message, token: accessToken, reload })
      })
    return () => controller.abort()
  }, [accessToken, reload])

  useEffect(() => {
    const controller = new AbortController()
    const load = view === 'week' ? listAssignmentWeek : listAssignments
    load(accessToken, query, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setResult({ data, query, token: accessToken, reload })
      })
      .catch(async (failure: unknown) => {
        const message = await assignmentError(failure, 'Không tải được lịch phân ca.')
        if (!controller.signal.aborted) setResult({ error: message, query, token: accessToken, reload })
      })
    return () => controller.abort()
  }, [accessToken, query, reload, view])

  function applyFilters(filters: AssignmentFilters) {
    setSelectedId(undefined)
    const range = view === 'week' ? weekRange(filters.from) : { from: filters.from, to: filters.to }
    if (view === 'week') form.setFieldsValue(range)
    setQuery((current) => ({ ...filters, ...range, keyword: filters.keyword?.trim(), page: 1, pageSize: current.pageSize }))
  }

  function changePeriod(period: 'week' | 'month') {
    form.setFieldsValue(currentDateRange(period))
    form.submit()
  }

  function beginCreate(date = todayInVietnam()) {
    if (!canCreate) return
    setNotice('')
    setCreateDate(date)
  }

  function saved(range: DateRange, count: number) {
    setCreateDate(undefined)
    setNotice(`Đã lưu ${count} lượt phân ca.`)
    const filters = { ...range, keyword: '', departmentId: undefined, shiftId: undefined, locationId: undefined }
    form.setFieldsValue(filters)
    applyFilters(filters)
  }

  function changeView(next: 'list' | 'week') {
    const today = todayInVietnam()
    const anchor = today >= query.from && today <= query.to ? today : query.from
    const range = next === 'week' ? weekRange(anchor) : { from: query.from, to: query.to }
    setView(next)
    setSelectedId(undefined)
    form.setFieldsValue(range)
    setQuery((current) => ({ ...current, ...range, page: 1 }))
  }

  function moveWeek(step: number) {
    const range = weekRange(addDays(query.from, step * 7))
    setSelectedId(undefined)
    form.setFieldsValue(range)
    setQuery((current) => ({ ...current, ...range, page: 1 }))
  }

  function toggleSelection(row: Assignment) {
    if (!loading) setSelectedId((current) => current === row.id ? undefined : row.id)
  }

  function beginEdit(row: Assignment) {
    if (!canCreate || loading) return
    setQuickEditRow(undefined)
    setNotice('')
    setEditTarget(row)
  }

  function quickEditFor(row: Assignment): AssignmentQuickEditActions | undefined {
    if (!canCreate || loading) return

    return {
      open: quickEditRow === row,
      onOpenChange: (open) => {
        if (open) {
          setSelectedId(row.id)
          setQuickEditRow(row)
        } else {
          setQuickEditRow((current) => current === row ? undefined : current)
        }
      },
      onEdit: () => beginEdit(row),
    }
  }

  function edited(range: DateRange) {
    setEditTarget(undefined)
    setNotice('Đã cập nhật lượt phân ca.')
    const visibleRange = view === 'week'
      ? weekRange(range.from)
      : range.from < query.from || range.from > query.to ? range : { from: query.from, to: query.to }
    form.setFieldsValue(visibleRange)
    setSelectedId(undefined)
    setQuery((current) => ({ ...current, ...visibleRange, page: 1 }))
    setReload((value) => value + 1)
  }

  async function confirmDelete() {
    if (!deleteTarget || deletePending.current) return
    deletePending.current = true
    setDeleting(true)
    setDeleteError('')
    try {
      await removeAssignment(accessToken, deleteTarget.id)
      setDeleteTarget(undefined)
      setSelectedId(undefined)
      setNotice(`Đã xóa ca ${deleteTarget.shiftName} ngày ${displayDate(deleteTarget.workDate)} của ${deleteTarget.employeeCode}.`)
      if (result?.data?.items.length === 1 && query.page > 1) {
        setQuery((current) => ({ ...current, page: current.page - 1 }))
      }
      setReload((value) => value + 1)
    } catch (failure) {
      setDeleteError(await assignmentError(failure, 'Không thể xóa lượt phân ca. Vui lòng thử lại.'))
    } finally {
      deletePending.current = false
      setDeleting(false)
    }
  }

  return (
    <Card>
      <div className="catalog-heading">
        <Typography.Title id="screen-title" level={1}>Phân ca làm việc</Typography.Title>
        {canEdit && <Space wrap size={[12, 8]}>
          <Typography.Text type="secondary" aria-live="polite">
            {selected
              ? `${selected.employeeCode} · ${selected.shiftName} · ${displayDate(selected.workDate)}`
              : 'Chọn một lượt phân ca để thao tác'}
          </Typography.Text>
          <Dropdown trigger={['click']} disabled={!selected} menu={{
            items: [
              { key: 'edit', label: 'Sửa lượt phân ca', disabled: !canCreate },
              { key: 'remove', label: 'Xóa lượt phân ca', danger: true },
            ],
            onClick: ({ key }) => {
              if (!selected) return
              if (key === 'edit') beginEdit(selected)
              if (key === 'remove') {
                setNotice('')
                setDeleteError('')
                setDeleteTarget(selected)
              }
            },
          }}>
            <Button disabled={!selected} aria-haspopup="menu">Thao tác</Button>
          </Dropdown>
          <Button type="primary" disabled={!canCreate} onClick={() => beginCreate()}>
            Thêm phân ca
          </Button>
        </Space>}
      </div>
      {canEdit && options && !canCreate && <Alert className="portal-alert" type="info" showIcon
        title="Cần có ca làm việc và điểm chấm công trước khi phân ca." />}
      <Form name="shiftAssignmentFilters" form={form} layout="vertical"
        initialValues={initialValues} onFinish={applyFilters}>
        <div className="assignment-filters">
          <Form.Item name="from" label={view === 'week' ? "Tuần chứa ngày" : "Từ ngày"} rules={[{ required: true, message: 'Chọn ngày bắt đầu.' }]}>
            <Input type="date" />
          </Form.Item>
          <Form.Item name="to" label="Đến ngày" hidden={view === 'week'} dependencies={['from']} rules={view === 'week' ? [] : [
            { required: true, message: 'Chọn ngày kết thúc.' },
            ({ getFieldValue }) => ({ validator: (_, value) => !value || !getFieldValue('from') ||
              validAssignmentRange(getFieldValue('from'), value)
              ? Promise.resolve() : Promise.reject(new Error('Chọn khoảng ngày hợp lệ, tối đa 31 ngày.')) }),
          ]}>
            <Input type="date" />
          </Form.Item>
          <Form.Item name="departmentId" label="Phòng ban">
            <Select aria-label="Phòng ban" allowClear placeholder="Tất cả phòng ban"
              options={options?.departments.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
          <Form.Item name="shiftId" label="Ca làm việc">
            <Select aria-label="Ca làm việc" allowClear placeholder="Tất cả ca"
              options={options?.shifts.map(({ id, code, name }) => ({ value: id, label: `${code} · ${name}` }))} />
          </Form.Item>
          <Form.Item name="locationId" label="Điểm chấm công">
            <Select aria-label="Điểm chấm công" allowClear placeholder="Tất cả điểm"
              options={options?.locations.map(({ id, name }) => ({ value: id, label: name }))} />
          </Form.Item>
          <Form.Item name="keyword" label="Tìm nhân viên">
            <Input allowClear maxLength={150} placeholder="Nhập mã hoặc họ tên" />
          </Form.Item>
        </div>
        <Space wrap className="assignment-period">
          <Button htmlType="submit" type="primary">Áp dụng bộ lọc</Button>
          <Button onClick={() => changePeriod('week')}>Tuần này</Button>
          {view === 'list' && <Button onClick={() => changePeriod('month')}>Tháng này</Button>}
          <Button onClick={() => {
            form.resetFields()
            form.setFieldsValue({
              ...currentDateRange(view === 'week' ? 'week' : 'month'),
              departmentId: undefined, shiftId: undefined, locationId: undefined, keyword: '',
            })
            form.submit()
          }}>Xóa bộ lọc</Button>
        </Space>
      </Form>
      {notice && <Alert className="portal-alert" type="success" showIcon closable title={notice} onClose={() => setNotice('')} />}
      {error && <Alert className="portal-alert" type="error" showIcon title={error}
        action={<Button size="small" onClick={() => setReload((value) => value + 1)}>Thử lại</Button>} />}
      <div className="assignment-view-bar">
        <Segmented aria-label="Chế độ xem" value={view} onChange={changeView}
          options={[{ value: 'list', label: 'Danh sách' }, { value: 'week', label: 'Lịch tuần' }]} />
        {view === 'week' && <Space wrap>
          <Button onClick={() => moveWeek(-1)}>Tuần trước</Button>
          <Typography.Text strong>{displayDate(query.from)} – {displayDate(query.to)}</Typography.Text>
          <Button onClick={() => moveWeek(1)}>Tuần sau</Button>
        </Space>}
      </div>
      {view === 'week' ? <ShiftAssignmentWeek from={query.from} loading={loading}
        rows={loading ? [] : result.data?.items ?? []} failed={Boolean(listError)}
        selectedId={selectedId} onToggle={toggleSelection} onCreate={canCreate ? beginCreate : undefined}
        quickEditFor={quickEditFor} />
        : <Table<Assignment> rowKey="id" columns={[{
          title: <span className="assignment-visually-hidden">Chọn</span>,
          key: 'select', width: 52, align: 'center',
          render: (_, row) => <span onClick={(event) => event.stopPropagation()}>
            <Checkbox checked={selected?.id === row.id} disabled={loading}
              aria-label={`Chọn ca ${row.shiftName} ngày ${displayDate(row.workDate)} của ${row.employeeCode}`}
              onChange={() => toggleSelection(row)} />
          </span>,
        }, ...columns]} dataSource={loading ? [] : result.data?.items ?? []}
        loading={loading} scroll={{ x: 1090 }}
        components={{ body: { row: ShiftAssignmentRow } }}
        rowClassName={(row) => selected?.id === row.id ? 'ant-table-row-selected assignment-row' : 'assignment-row'}
        onRow={(row): ShiftAssignmentRowProps => ({ onClick: () => toggleSelection(row), quickEdit: quickEditFor(row) })}
        locale={{ emptyText: listError ? 'Chưa tải được lịch phân ca' : loading ? 'Đang tải…' : 'Chưa có lượt phân ca' }}
        pagination={{
          current: query.page, pageSize: query.pageSize, total: result?.data?.total ?? 0,
          showTotal: (total) => `${total} lượt phân ca`,
          showSizeChanger: true, pageSizeOptions: [5, 10, 20, 50, 100],
          onChange: (page, pageSize) => {
            setSelectedId(undefined)
            setQuery((current) => ({ ...current, page: current.pageSize === pageSize ? page : 1, pageSize }))
          },
        }} />}
      {canEdit && deleteTarget && <Modal open title="Xóa lượt phân ca" okText="Xóa lượt phân ca" cancelText="Hủy"
        okButtonProps={{ danger: true }} cancelButtonProps={{ disabled: deleting }} confirmLoading={deleting}
        closable={!deleting} keyboard={!deleting} onOk={confirmDelete}
        onCancel={() => { if (!deletePending.current) setDeleteTarget(undefined) }}>
        <Typography.Paragraph>
          Xóa <strong>{deleteTarget.shiftName}</strong> ngày <strong>{displayDate(deleteTarget.workDate)}</strong>
          {' của '}{deleteTarget.employeeName} ({deleteTarget.employeeCode}) tại {deleteTarget.locationName}?
        </Typography.Paragraph>
        {deleteError && <Alert type="error" showIcon title={deleteError} />}
      </Modal>}
      {canCreate && editTarget && options && <ShiftAssignmentDialog accessToken={accessToken} options={options}
        assignment={editTarget} onCancel={() => setEditTarget(undefined)} onSaved={edited} />}
      {canCreate && createDate && options && <ShiftAssignmentDialog accessToken={accessToken} options={options}
        defaultDate={createDate} onCancel={() => setCreateDate(undefined)} onSaved={saved} />}
    </Card>
  )
}
