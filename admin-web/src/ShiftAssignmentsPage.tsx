import { useEffect, useState } from 'react'
import { Alert, Button, Card, Form, Input, Select, Space, Table, Typography } from 'antd'
import type { TableColumnsType } from 'antd'
import ShiftAssignmentDialog from './ShiftAssignmentDialog'
import { assignmentError, currentDateRange, listAssignmentOptions, listAssignments, validAssignmentRange } from './shiftAssignments'
import type { Assignment, AssignmentFilters, AssignmentOptions, AssignmentPage, AssignmentQuery, DateRange } from './shiftAssignments'

const columns: TableColumnsType<Assignment> = [
  { title: 'Ngày làm', dataIndex: 'workDate', width: 115, render: (date: string) => date.split('-').reverse().join('/') },
  { title: 'Mã NV', dataIndex: 'employeeCode', width: 110 },
  { title: 'Họ và tên', dataIndex: 'employeeName', width: 195 },
  { title: 'Phòng ban', dataIndex: 'departmentName', width: 165, render: (name: string | null) => name ?? '—' },
  { title: 'Ca làm việc', dataIndex: 'shiftName', width: 155 },
  { title: 'Giờ làm', key: 'time', width: 120, render: (_, row) => `${row.startTime.slice(0, 5)}–${row.endTime.slice(0, 5)}` },
  { title: 'Điểm chấm công', dataIndex: 'locationName' },
]

export default function ShiftAssignmentsPage({ accessToken }: { accessToken: string }) {
  const [form] = Form.useForm<AssignmentFilters>()
  const [query, setQuery] = useState<AssignmentQuery>(() => ({ ...currentDateRange('month'), page: 1, pageSize: 20 }))
  const [reload, setReload] = useState(0)
  const [creating, setCreating] = useState(false)
  const [notice, setNotice] = useState('')
  const [optionResult, setOptionResult] = useState<{ token: string; reload: number; data?: AssignmentOptions; error?: string }>()
  const [result, setResult] = useState<{
    query: AssignmentQuery; token: string; reload: number; data?: AssignmentPage; error?: string
  }>()

  const loading = result?.query !== query || result.token !== accessToken || result.reload !== reload
  const listError = loading ? undefined : result.error
  const options = optionResult?.data
  const optionError = optionResult?.token === accessToken && optionResult.reload === reload ? optionResult.error : undefined
  const canCreate = Boolean(options?.shifts.length && options.locations.length)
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
    listAssignments(accessToken, query, controller.signal)
      .then((data) => {
        if (!controller.signal.aborted) setResult({ data, query, token: accessToken, reload })
      })
      .catch(async (failure: unknown) => {
        const message = await assignmentError(failure, 'Không tải được lịch phân ca.')
        if (!controller.signal.aborted) setResult({ error: message, query, token: accessToken, reload })
      })
    return () => controller.abort()
  }, [accessToken, query, reload])

  function applyFilters(filters: AssignmentFilters) {
    setQuery((current) => ({ ...filters, keyword: filters.keyword?.trim(), page: 1, pageSize: current.pageSize }))
  }

  function changePeriod(period: 'week' | 'month') {
    form.setFieldsValue(currentDateRange(period))
    form.submit()
  }

  function saved(range: DateRange, count: number) {
    setCreating(false)
    setNotice(`Đã lưu ${count} lượt phân ca.`)
    const filters = { ...range, keyword: '', departmentId: undefined, shiftId: undefined }
    form.setFieldsValue(filters)
    applyFilters(filters)
  }

  return (
    <Card>
      <div className="catalog-heading">
        <Typography.Title id="screen-title" level={1}>Phân ca làm việc</Typography.Title>
        <Button type="primary" disabled={!canCreate} onClick={() => { setNotice(''); setCreating(true) }}>
          Thêm phân ca
        </Button>
      </div>
      {options && !canCreate && <Alert className="portal-alert" type="info" showIcon
        title="Cần có ca làm việc và điểm chấm công trước khi phân ca." />}
      <Form name="shiftAssignmentFilters" form={form} layout="vertical"
        initialValues={currentDateRange('month')} onFinish={applyFilters}>
        <div className="assignment-filters">
          <Form.Item name="from" label="Từ ngày" rules={[{ required: true, message: 'Chọn ngày bắt đầu.' }]}>
            <Input type="date" />
          </Form.Item>
          <Form.Item name="to" label="Đến ngày" dependencies={['from']} rules={[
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
          <Form.Item name="keyword" label="Tìm nhân viên">
            <Input allowClear maxLength={150} placeholder="Nhập mã hoặc họ tên" />
          </Form.Item>
        </div>
        <Space wrap className="assignment-period">
          <Button htmlType="submit" type="primary">Áp dụng bộ lọc</Button>
          <Button onClick={() => changePeriod('week')}>Tuần này</Button>
          <Button onClick={() => changePeriod('month')}>Tháng này</Button>
          <Button onClick={() => { form.resetFields(); form.submit() }}>Xóa bộ lọc</Button>
        </Space>
      </Form>
      {notice && <Alert className="portal-alert" type="success" showIcon closable title={notice} onClose={() => setNotice('')} />}
      {error && <Alert className="portal-alert" type="error" showIcon title={error}
        action={<Button size="small" onClick={() => setReload((value) => value + 1)}>Thử lại</Button>} />}
      <Table<Assignment> rowKey="id" columns={columns} dataSource={result?.data?.items ?? []}
        loading={loading} scroll={{ x: 1050 }}
        locale={{ emptyText: listError ? 'Chưa tải được lịch phân ca' : loading ? 'Đang tải…' : 'Chưa có lượt phân ca' }}
        pagination={{
          current: query.page, pageSize: query.pageSize, total: result?.data?.total ?? 0,
          showTotal: (total) => `${total} lượt phân ca`,
          showSizeChanger: true, pageSizeOptions: [5, 10, 20, 50, 100],
          onChange: (page, pageSize) => setQuery((current) => ({
            ...current, page: current.pageSize === pageSize ? page : 1, pageSize,
          })),
        }} />
      {creating && options && <ShiftAssignmentDialog accessToken={accessToken} options={options}
        onCancel={() => setCreating(false)} onSaved={saved} />}
    </Card>
  )
}
