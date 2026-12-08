import { lazy, Suspense } from 'react'
import { Form, Input, InputNumber } from 'antd'
import type { FormInstance } from 'antd'
import { timeWithSeconds } from './catalog'
import type { CatalogInput } from './catalog'

const WorkLocationMap = lazy(() => import('./WorkLocationMap'))

export function ShiftFields() {
  return (
    <div className="employee-form-fields">
      <Form.Item name="startTime" label="Giờ bắt đầu" rules={[{ required: true, message: 'Chọn giờ bắt đầu.' }]}>
        <Input type="time" step={1} />
      </Form.Item>
      <Form.Item name="endTime" label="Giờ kết thúc" dependencies={['startTime']} rules={[
        { required: true, message: 'Chọn giờ kết thúc.' },
        ({ getFieldValue }) => ({ validator: (_, value: string | undefined) => {
          const start = getFieldValue('startTime') as string | undefined
          if (!value || !start || timeWithSeconds(value) > timeWithSeconds(start)) return Promise.resolve()
          return Promise.reject(new Error('Giờ kết thúc phải sau giờ bắt đầu trong cùng ngày.'))
        } }),
      ]}>
        <Input type="time" step={1} />
      </Form.Item>
      <Form.Item name="lateGraceMin" label="Cho phép đi muộn (phút)"
        rules={[{ type: 'integer', min: 0, max: 2147483647, required: true, message: 'Nhập số phút nguyên không âm.' }]}>
        <InputNumber min={0} max={2147483647} precision={0} className="work-field-number" />
      </Form.Item>
      <Form.Item name="earlyLeaveGraceMin" label="Cho phép về sớm (phút)"
        rules={[{ type: 'integer', min: 0, max: 2147483647, required: true, message: 'Nhập số phút nguyên không âm.' }]}>
        <InputNumber min={0} max={2147483647} precision={0} className="work-field-number" />
      </Form.Item>
    </div>
  )
}

export function WorkLocationFields({ form, saving }: { form: FormInstance<CatalogInput>; saving: boolean }) {
  const latitude = Form.useWatch('latitude', form)
  const longitude = Form.useWatch('longitude', form)
  const radius = Form.useWatch('radiusM', form)

  return (
    <>
      <Form.Item name="address" label="Địa chỉ">
        <Input maxLength={300} />
      </Form.Item>
      <div className="employee-form-fields">
        <Form.Item name="latitude" label="Vĩ độ"
          rules={[{ type: 'number', min: -90, max: 90, required: true, message: 'Nhập vĩ độ từ −90 đến 90.' }]}>
          <InputNumber min={-90} max={90} precision={6} step={0.000001} className="work-field-number" />
        </Form.Item>
        <Form.Item name="longitude" label="Kinh độ"
          rules={[{ type: 'number', min: -180, max: 180, required: true, message: 'Nhập kinh độ từ −180 đến 180.' }]}>
          <InputNumber min={-180} max={180} precision={6} step={0.000001} className="work-field-number" />
        </Form.Item>
        <Form.Item name="radiusM" label="Bán kính (m)"
          rules={[{ type: 'integer', min: 1, max: 2147483647, required: true, message: 'Nhập bán kính nguyên dương.' }]}>
          <InputNumber min={1} max={2147483647} precision={0} className="work-field-number" />
        </Form.Item>
        <Form.Item name="wifiSsid" label="Tên Wi-Fi (SSID)">
          <Input maxLength={100} />
        </Form.Item>
        <Form.Item name="wifiBssid" label="Địa chỉ Wi-Fi (BSSID)">
          <Input maxLength={50} />
        </Form.Item>
      </div>
      <p>Chọn vị trí trên bản đồ hoặc nhập trực tiếp vĩ độ và kinh độ.</p>
      <Suspense fallback={<p role="status">Đang tải bản đồ…</p>}>
        <WorkLocationMap latitude={latitude} longitude={longitude} radius={radius}
          onPick={(lat, lng) => {
            if (!saving) form.setFieldsValue({ latitude: lat, longitude: lng })
          }} />
      </Suspense>
    </>
  )
}
