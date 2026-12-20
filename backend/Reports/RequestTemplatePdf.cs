using System.Globalization;
using QRCoder;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal sealed record RequestTemplateData(string Code, string Name, bool DeductLeave);

internal sealed record ExplanationPdfData(string RequestCode, string EmployeeCode, string EmployeeName,
    string? DepartmentName, string? PositionName, string? Phone, string? Email, DateOnly WorkDate,
    string? ShiftName, TimeOnly? StartTime, TimeOnly? EndTime, string? LocationName, string CheckType,
    DateTime RequestedUtc, DateTime? RequestedOutUtc, string Reason, string Status, string? RejectReason,
    DateTime CreatedUtc, bool DeductLeave, bool HasEvidence, DateTime? CheckInUtc, DateTime? CheckOutUtc);

internal static class RequestTemplatePdf
{
    private const string Ink = "#182334";
    private const string Rule = "#62728A";
    private static readonly (string Role, string Hint)[] Signatures =
        [("Người làm đơn", "(Ký và ghi rõ họ tên)"), ("Quản lý trực tiếp", "(Ý kiến, ngày và chữ ký)"),
            ("Người có thẩm quyền", "(Kết quả, ngày và chữ ký)")];

    public static byte[] Render(RequestTemplateData template) => Render(template, null, null);

    public static byte[] RenderExplanation(ExplanationPdfData request)
    {
        using var qrData = QRCodeGenerator.GenerateQrCode(request.RequestCode, QRCodeGenerator.ECCLevel.M);
        using var qr = new SvgQRCode(qrData);
        return Render(new RequestTemplateData("EXPLAIN", "Giải trình chấm công", request.DeductLeave),
            request, qr.GetGraphic(4));
    }

    private static byte[] Render(RequestTemplateData template, ExplanationPdfData? request, string? qr)
    {
        var code = template.Code.ToUpperInvariant();
        var explanation = code == "EXPLAIN";
        var leave = code == "LEAVE" || template.DeductLeave;
        var title = code switch
        {
            "EXPLAIN" => "Đơn giải trình chấm công",
            "LEAVE" => "Đơn xin nghỉ phép",
            _ when template.Name.Equals("Đơn", StringComparison.OrdinalIgnoreCase)
                || template.Name.StartsWith("Đơn ", StringComparison.OrdinalIgnoreCase) => template.Name,
            _ => $"Đơn {template.Name}"
        };

        return Document.Create(doc => doc.Page(page =>
        {
            page.Size(PageSizes.A4);
            page.MarginHorizontal(62);
            page.MarginVertical(49);
            page.DefaultTextStyle(style => style.FontSize(11).FontColor(Ink));
            page.Content().Column(form =>
            {
                form.Spacing(12);
                form.Item().Row(row =>
                {
                    row.RelativeItem(2).AlignCenter().Column(unit =>
                    {
                        unit.Item().Text("[TÊN ĐƠN VỊ]").Bold();
                        unit.Item().PaddingTop(5).Text("Số: ……… / ………");
                    });
                    row.RelativeItem(3).AlignCenter().Column(header =>
                    {
                        header.Item().AlignCenter().Text("CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM").Bold();
                        header.Item().PaddingTop(4).AlignCenter().Text("Độc lập – Tự do – Hạnh phúc").Bold();
                        header.Item().PaddingTop(3).AlignCenter().Width(132).LineHorizontal(0.6f).LineColor(Ink);
                        header.Item().PaddingTop(8).AlignCenter()
                            .Text(request is null ? "………………, ngày …… tháng …… năm 20……"
                                : $"Ngày lập đơn: {Vietnam(request.CreatedUtc).ToString("dd/MM/yyyy", CultureInfo.InvariantCulture)}")
                            .Italic();
                    });
                });
                form.Item().PaddingTop(5).Column(heading =>
                {
                    heading.Item().AlignCenter().Text(title.ToUpperInvariant()).FontSize(17).Bold();
                    heading.Item().PaddingTop(5).AlignCenter()
                        .Text($"Mã loại đơn: {template.Code} · Trừ quỹ phép: {(template.DeductLeave ? "Có" : "Không")}")
                        .Italic().FontColor(Rule);
                });
                if (request is not null && qr is not null)
                {
                    form.Item().Row(row =>
                    {
                        row.RelativeItem().AlignMiddle().Column(info =>
                        {
                            info.Item().Text($"Mã đơn: {request.RequestCode}").Bold();
                            info.Item().Text($"Trạng thái: {StatusLabel(request.Status)}");
                        });
                        row.ConstantItem(92).AlignCenter().Column(marker =>
                        {
                            marker.Item().AlignCenter().Width(60).Height(60).Svg(qr);
                            marker.Item().AlignCenter().Text("QR đối chiếu mã đơn").FontSize(8);
                        });
                    });
                }
                form.Item().Text(text =>
                {
                    text.Span("Kính gửi: ").Bold();
                    text.Span("Trưởng bộ phận và Bộ phận Nhân sự");
                });
                form.Item().Row(row =>
                {
                    row.Spacing(18);
                    Field(row.RelativeItem(3), "Họ và tên:", request?.EmployeeName);
                    Field(row.RelativeItem(2), "Mã NV:", request?.EmployeeCode);
                });
                form.Item().Row(row =>
                {
                    row.Spacing(18);
                    Field(row.RelativeItem(3), "Phòng ban:", request is null ? null : ValueOrDash(request.DepartmentName));
                    Field(row.RelativeItem(2), "Chức vụ:", request is null ? null : ValueOrDash(request.PositionName));
                });
                Field(form.Item(), "Thông tin liên hệ (SĐT / Email):", request is null ? null
                    : ValueOrDash(string.Join(" · ", new[] { request.Phone, request.Email }.Where(value => !string.IsNullOrWhiteSpace(value)))));

                if (request is not null)
                {
                    var day = request.WorkDate.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
                    var shiftHours = request.StartTime is TimeOnly start && request.EndTime is TimeOnly end
                        ? $"{start.ToString("HH:mm", CultureInfo.InvariantCulture)}–{end.ToString("HH:mm", CultureInfo.InvariantCulture)}" : "—";
                    var direction = request.CheckType == "OUT" ? "Ra ca"
                        : request.RequestedOutUtc.HasValue ? "Vào ca và ra ca" : "Vào ca";
                    var proposed = $"{(request.CheckType == "OUT" ? "OUT" : "IN")} {Punch(request.RequestedUtc)}";
                    if (request.RequestedOutUtc is DateTime outUtc) proposed += $" · OUT {Punch(outUtc)}";
                    Field(form.Item(), "Ngày và ca cần giải trình:", $"{day} · {ValueOrDash(request.ShiftName)} · {shiftHours}");
                    Field(form.Item(), "Điểm chấm công:", ValueOrDash(request.LocationName));
                    Field(form.Item(), "Lượt cần điều chỉnh:", direction);
                    Field(form.Item(), "Giờ đã ghi nhận (hiện tại):", $"IN: {Punch(request.CheckInUtc)} · OUT: {Punch(request.CheckOutUtc)}");
                    Field(form.Item(), "Giờ đề nghị xác nhận thực tế:", proposed);
                }
                else if (explanation)
                {
                    form.Item().Text(text =>
                    {
                        text.Span("Ngày và ca cần giải trình: ").Bold();
                        text.Span("Ngày ……/……/20…… · Tên ca: ……………… · Giờ ca: ………………");
                    });
                    Field(form.Item(), "Điểm chấm công:");
                    form.Item().Row(row =>
                    {
                        row.Spacing(5);
                        row.AutoItem().Text("Lượt cần điều chỉnh:").Bold();
                        Checkbox(row.AutoItem(), "Vào ca");
                        Checkbox(row.AutoItem(), "Ra ca");
                        row.AutoItem().Text("Giờ đã ghi nhận: ………………");
                        Checkbox(row.AutoItem(), "Chưa ghi nhận");
                    });
                    Field(form.Item(), "Giờ đề nghị xác nhận thực tế:");
                }
                else
                {
                    form.Item().Text(text =>
                    {
                        text.Span("Thời gian áp dụng: ").Bold();
                        text.Span("Từ ngày ……/……/20…… đến hết ngày ……/……/20……");
                    });
                    if (leave)
                    {
                        form.Item().Width(250).Row(row =>
                        {
                            Field(row.RelativeItem(), "Số ngày nghỉ đề nghị:");
                            row.AutoItem().PaddingLeft(5).Text("ngày");
                        });
                    }
                }

                form.Item().Text(explanation ? "Diễn biến và lý do giải trình:" : "Nội dung đề nghị và lý do:").Bold();
                if (request is null)
                {
                    form.Item().Column(lines =>
                    {
                        for (var line = 0; line < 3; line++)
                            lines.Item().Height(20).BorderBottom(0.5f).BorderColor(Rule);
                    });
                    Field(form.Item(), explanation ? "Ảnh minh chứng kèm theo (bắt buộc khi gửi trên ứng dụng):"
                        : "Tài liệu kèm theo (nếu có):");
                }
                else
                {
                    form.Item().Text(request.Reason);
                    Field(form.Item(), "Ảnh minh chứng kèm theo:",
                        request.HasEvidence ? "Đã đính kèm trong hồ sơ điện tử" : "Chưa có ảnh trong hồ sơ");
                    if (!string.IsNullOrWhiteSpace(request.RejectReason))
                        Field(form.Item(), "Lý do từ chối:", request.RejectReason);
                }
                form.Item().PaddingTop(5)
                    .Text("Tôi xác nhận thông tin đã cung cấp là đúng và kính đề nghị xem xét, giải quyết.").Italic();
                form.Item().ShowEntire().PaddingTop(7).Row(row =>
                {
                    foreach (var (role, hint) in Signatures)
                        row.RelativeItem().AlignCenter().Column(signature =>
                        {
                            signature.Item().AlignCenter().Text(role).Bold();
                            signature.Item().PaddingTop(4).AlignCenter().Text(hint).Italic().FontSize(9);
                            signature.Item().Height(55);
                        });
                });
            });

            page.Footer().Row(row =>
            {
                row.RelativeItem().Text(request is null ? $"Mẫu {title.ToLowerInvariant()} ({template.Code})" : $"{title} · {request.RequestCode}").FontColor(Rule).FontSize(8);
                row.AutoItem().Text(text =>
                {
                    text.DefaultTextStyle(style => style.FontSize(8).FontColor(Rule));
                    text.Span("Trang ");
                    text.CurrentPageNumber();
                    text.Span(" / ");
                    text.TotalPages();
                });
            });
        })).GeneratePdf();
    }

    private static void Field(IContainer container, string label, string? value = null) => container.Row(row =>
    {
        row.Spacing(6);
        row.AutoItem().Text(label).Bold();
        if (value is null)
            row.RelativeItem().Height(13).BorderBottom(0.5f).BorderColor(Rule);
        else
            row.RelativeItem().Text(value);
    });

    private static string ValueOrDash(string? value) => string.IsNullOrWhiteSpace(value) ? "—" : value;

    private static DateTime Vietnam(DateTime utc) => utc.AddHours(7);

    private static string Punch(DateTime? utc) => utc is DateTime value
        ? Vietnam(value).ToString("HH:mm", CultureInfo.InvariantCulture)
        : "Chưa ghi nhận";

    private static string StatusLabel(string status) => status switch
    {
        "Pending" => "Chờ duyệt",
        "Approved" => "Đã duyệt",
        "Rejected" => "Từ chối",
        "Cancelled" => "Đã hủy",
        _ => status
    };

    private static void Checkbox(IContainer container, string caption) => container.Row(row =>
    {
        row.Spacing(3);
        row.ConstantItem(7).PaddingTop(3).Height(7).Border(0.7f).BorderColor(Ink);
        row.AutoItem().Text(caption);
    });
}
