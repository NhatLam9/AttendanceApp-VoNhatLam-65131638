import { Button, Modal } from 'antd'
import type { CatalogEntry } from './catalog'

export default function RequestTemplateDialog({ entry, onClose }: { entry: CatalogEntry; onClose: () => void }) {
  const code = entry.code?.toUpperCase()
  const isExplanation = code === 'EXPLAIN'
  const isLeave = code === 'LEAVE' || entry.deductLeave === true
  const title = /^đơn(?:\s|$)/iu.test(entry.name) ? entry.name : `Đơn ${entry.name}`

  return <Modal open title={`Mẫu đơn · ${entry.name}`} width={820}
    footer={<Button onClick={onClose}>Đóng</Button>} onCancel={onClose}>
    <p className="request-template-note">
      Mẫu tham khảo · Mã loại đơn {entry.code ?? '—'} · Trừ quỹ phép {entry.deductLeave ? 'Có' : 'Không'}
    </p>
    <article className="request-template-document" aria-label={title}>
      <header className="request-template-header">
        <div><strong>[Tên đơn vị]</strong><br />Số đơn [Số văn bản]</div>
        <div><strong>CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM</strong><br />Độc lập – Tự do – Hạnh phúc</div>
      </header>
      <p className="request-template-date">[Địa danh], ngày … tháng … năm …</p>
      <h2>{title}</h2>
      <p><strong>Kính gửi</strong> [Trưởng bộ phận và bộ phận Nhân sự]</p>
      <dl className="request-template-fields">
        <dt>Họ và tên</dt><dd>[Họ tên người làm đơn]</dd>
        <dt>Mã nhân viên</dt><dd>[Mã nhân viên]</dd>
        <dt>Phòng ban · Chức vụ</dt><dd>[Phòng ban] · [Chức vụ]</dd>
        <dt>Thông tin liên hệ</dt><dd>[Số điện thoại hoặc email]</dd>
        {isExplanation ? <>
          <dt>Ngày và ca cần giải trình</dt><dd>[Ngày làm] · [Tên ca] · [Giờ ca]</dd>
          <dt>Điểm chấm công</dt><dd>[Tên điểm làm việc]</dd>
          <dt>Lượt cần điều chỉnh</dt><dd>[Vào ca hoặc ra ca] · [Giờ đã ghi nhận hoặc chưa ghi nhận]</dd>
          <dt>Giờ đề nghị xác nhận</dt><dd>[Giờ vào/ra thực tế]</dd>
        </> : <>
          <dt>Thời gian áp dụng</dt><dd>Từ [Ngày bắt đầu] đến [Ngày kết thúc]</dd>
          {isLeave && <>
            <dt>Số ngày nghỉ đề nghị</dt><dd>[Số ngày nghỉ]</dd>
            <dt>Bàn giao công việc</dt><dd>[Công việc] · [Người tiếp nhận] · [Thời hạn bàn giao]</dd>
          </>}
        </>}
      </dl>
      <p><strong>{isExplanation ? 'Diễn biến và lý do giải trình' : 'Nội dung đề nghị và lý do'}</strong></p>
      <p>[Trình bày nội dung và lý do cụ thể để người có thẩm quyền xem xét.]</p>
      <p><strong>Tài liệu kèm theo</strong> [Liệt kê tài liệu, nếu có]</p>
      <p>Tôi xác nhận thông tin đã cung cấp là đúng và kính đề nghị xem xét, giải quyết.</p>
      <footer className="request-template-signatures">
        <div><strong>Người làm đơn</strong><br />Ký và ghi rõ họ tên</div>
        <div><strong>Quản lý trực tiếp</strong><br />Ý kiến, ngày và chữ ký</div>
        <div><strong>Người có thẩm quyền</strong><br />Kết quả, ngày và chữ ký</div>
      </footer>
    </article>
  </Modal>
}
