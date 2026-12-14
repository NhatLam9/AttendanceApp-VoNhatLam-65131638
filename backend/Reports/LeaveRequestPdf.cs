using System.Globalization;
using QRCoder;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal sealed record LeaveRequestPdfData(string RequestCode, string EmployeeCode, string EmployeeName,
    string? DepartmentName, DateOnly FromDate, DateOnly ToDate, decimal LeaveDays, string Reason, string Status,
    string? RejectReason, DateTime CreatedUtc, DateTime? ReviewedUtc, string? ReviewerName);

internal static class LeaveRequestPdf
{
    private static readonly CultureInfo Vietnamese = CultureInfo.GetCultureInfo("vi-VN");

    public static byte[] Render(LeaveRequestPdfData request)
    {
        using var code = QRCodeGenerator.GenerateQrCode(request.RequestCode, QRCodeGenerator.ECCLevel.M);
        using var svg = new SvgQRCode(code);
        var qr = svg.GetGraphic(4);

        return Document.Create(document => document.Page(page =>
        {
            page.Size(PageSizes.A4);
            page.Margin(42);
            page.DefaultTextStyle(style => style.FontSize(11).FontColor("#1C3043"));
            page.Header().PaddingBottom(18).Text("HỆ THỐNG CHẤM CÔNG").FontSize(10).Bold().FontColor("#45637D");

            page.Content().Column(column =>
            {
                column.Spacing(16);
                column.Item().Row(row =>
                {
                    row.RelativeItem().Column(title =>
                    {
                        title.Item().Text("Đơn xin nghỉ phép").Bold().FontSize(25);
                        title.Item().PaddingTop(6).Text($"Mã đơn: {request.RequestCode}");
                        title.Item().PaddingTop(4).Text($"Trạng thái: {StatusLabel(request.Status)}").Bold();
                    });
                    row.ConstantItem(100).Column(marker =>
                    {
                        marker.Item().AlignCenter().Width(76).Height(76).Svg(qr);
                        marker.Item().AlignCenter().Text("Mã tra cứu nội bộ").FontSize(8);
                    });
                });

                column.Item().Border(0.5f).BorderColor(Colors.Grey.Lighten2).Padding(13).Column(details =>
                {
                    details.Spacing(5);
                    details.Item().Text("Thông tin nhân viên").Bold();
                    details.Item().Text($"Họ tên: {request.EmployeeName}");
                    details.Item().Text($"Mã nhân viên: {request.EmployeeCode}");
                    if (!string.IsNullOrWhiteSpace(request.DepartmentName))
                        details.Item().Text($"Phòng ban: {request.DepartmentName}");
                });

                column.Item().Column(details =>
                {
                    details.Spacing(5);
                    details.Item().Text("Thời gian xin nghỉ").Bold();
                    details.Item().Text($"{Date(request.FromDate)} – {Date(request.ToDate)}");
                    details.Item().Text($"Số ngày nghỉ: {request.LeaveDays.ToString("0.#", Vietnamese)}");
                    details.Item().Text($"Ngày gửi: {VietnamTime(request.CreatedUtc)}");
                });

                column.Item().Column(reason =>
                {
                    reason.Item().Text("Lý do xin nghỉ").Bold();
                    reason.Item().PaddingTop(5).Text(request.Reason);
                });

                if (request.ReviewedUtc is DateTime reviewedUtc)
                {
                    column.Item().Column(review =>
                    {
                        review.Item().Text("Thông tin xử lý").Bold();
                        if (!string.IsNullOrWhiteSpace(request.ReviewerName))
                            review.Item().Text($"Người xử lý: {request.ReviewerName}");
                        review.Item().Text($"Thời điểm xử lý: {VietnamTime(reviewedUtc)}");
                    });
                }

                if (request.Status == "Rejected" && !string.IsNullOrWhiteSpace(request.RejectReason))
                {
                    column.Item().Column(rejection =>
                    {
                        rejection.Item().Text("Lý do từ chối").Bold();
                        rejection.Item().PaddingTop(5).Text(request.RejectReason);
                    });
                }
            });

            page.Footer().AlignRight().Text(text =>
            {
                text.Span("Trang ");
                text.CurrentPageNumber();
                text.Span(" / ");
                text.TotalPages();
            });
        })).GeneratePdf();
    }

    private static string Date(DateOnly date) => date.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);

    private static string VietnamTime(DateTime utc) =>
        new DateTimeOffset(DateTime.SpecifyKind(utc, DateTimeKind.Utc)).ToOffset(TimeSpan.FromHours(7))
            .ToString("dd/MM/yyyy HH:mm", CultureInfo.InvariantCulture);

    private static string StatusLabel(string status) => status switch
    {
        "Pending" => "Chờ duyệt",
        "Approved" => "Đã duyệt",
        "Rejected" => "Từ chối",
        "Cancelled" => "Đã hủy",
        _ => status
    };
}
