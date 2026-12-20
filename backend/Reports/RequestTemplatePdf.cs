using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal sealed record RequestTemplateData(string Code, string Name, bool DeductLeave);

internal static class RequestTemplatePdf
{
    private const string Ink = "#182334";
    private const string Rule = "#62728A";
    private static readonly (string Role, string Hint)[] Signatures =
        [("Người làm đơn", "(Ký và ghi rõ họ tên)"), ("Quản lý trực tiếp", "(Ý kiến, ngày và chữ ký)"),
            ("Người có thẩm quyền", "(Kết quả, ngày và chữ ký)")];

    public static byte[] Render(RequestTemplateData template)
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
                            .Text("………………, ngày …… tháng …… năm 20……").Italic();
                    });
                });
                form.Item().PaddingTop(5).Column(heading =>
                {
                    heading.Item().AlignCenter().Text(title.ToUpperInvariant()).FontSize(17).Bold();
                    heading.Item().PaddingTop(5).AlignCenter()
                        .Text($"Mã loại đơn: {template.Code} · Trừ quỹ phép: {(template.DeductLeave ? "Có" : "Không")}")
                        .Italic().FontColor(Rule);
                });
                form.Item().Text(text =>
                {
                    text.Span("Kính gửi: ").Bold();
                    text.Span("Trưởng bộ phận và Bộ phận Nhân sự");
                });
                form.Item().Row(row =>
                {
                    row.Spacing(18);
                    Field(row.RelativeItem(3), "Họ và tên:");
                    Field(row.RelativeItem(2), "Mã NV:");
                });
                form.Item().Row(row =>
                {
                    row.Spacing(18);
                    Field(row.RelativeItem(3), "Phòng ban:");
                    Field(row.RelativeItem(2), "Chức vụ:");
                });
                Field(form.Item(), "Thông tin liên hệ (SĐT / Email):");

                if (explanation)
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
                form.Item().Column(lines =>
                {
                    for (var line = 0; line < 3; line++)
                        lines.Item().Height(20).BorderBottom(0.5f).BorderColor(Rule);
                });
                Field(form.Item(), explanation ? "Ảnh minh chứng kèm theo (bắt buộc khi gửi trên ứng dụng):"
                    : "Tài liệu kèm theo (nếu có):");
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
                row.RelativeItem().Text($"Mẫu {title.ToLowerInvariant()} ({template.Code})").FontColor(Rule).FontSize(8);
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

    private static void Field(IContainer container, string label) => container.Row(row =>
    {
        row.Spacing(6);
        row.AutoItem().Text(label).Bold();
        row.RelativeItem().Height(13).BorderBottom(0.5f).BorderColor(Rule);
    });

    private static void Checkbox(IContainer container, string caption) => container.Row(row =>
    {
        row.Spacing(3);
        row.ConstantItem(7).PaddingTop(3).Height(7).Border(0.7f).BorderColor(Ink);
        row.AutoItem().Text(caption);
    });
}
