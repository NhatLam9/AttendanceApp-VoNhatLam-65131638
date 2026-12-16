using System.Globalization;
using AttendanceApp.Controllers;
using ClosedXML.Excel;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal static class AttendanceReport
{
    private static readonly string[] Headers =
        ["Ngày", "Mã NV", "Nhân viên", "Ca làm và điểm chấm công", "Giờ vào", "Giờ ra", "Trạng thái"];

    public static byte[] Pdf(IReadOnlyList<AdminAttendanceShift> rows, DateOnly from, DateOnly to) =>
        Document.Create(document => document.Page(page =>
        {
            page.Size(PageSizes.A4.Landscape());
            page.Margin(28);
            page.DefaultTextStyle(style => style.FontSize(9));
            page.Header().PaddingBottom(12).Column(column =>
            {
                column.Item().Text("Báo cáo chấm công").Bold().FontSize(17);
                column.Item().Text(Period(from, to));
            });
            page.Content().Table(table =>
            {
                table.ColumnsDefinition(columns =>
                {
                    foreach (var width in new[] { 1f, .9f, 1.5f, 2.4f, .8f, .8f, 1.5f })
                        columns.RelativeColumn(width);
                });
                table.Header(header =>
                {
                    foreach (var heading in Headers)
                        header.Cell().Background(Colors.Grey.Lighten3).Padding(5).Text(heading).Bold();
                });
                if (rows.Count == 0)
                    table.Cell().ColumnSpan((uint)Headers.Length).Padding(6).Text("Không có dữ liệu theo bộ lọc.");
                foreach (var row in rows)
                    foreach (var value in Values(row))
                        table.Cell().BorderBottom(0.5f).BorderColor(Colors.Grey.Lighten2).Padding(5).Text(value);
            });
            page.Footer().AlignRight().Text(text =>
            {
                text.Span("Trang ");
                text.CurrentPageNumber();
            });
        })).GeneratePdf();

    public static byte[] Excel(IReadOnlyList<AdminAttendanceShift> rows, DateOnly from, DateOnly to)
    {
        using var workbook = new XLWorkbook();
        var sheet = workbook.AddWorksheet("Chấm công");
        sheet.Cell(1, 1).Value = "Báo cáo chấm công";
        sheet.Cell(1, 1).Style.Font.Bold = true;
        sheet.Cell(2, 1).Value = Period(from, to);
        for (var col = 0; col < Headers.Length; col++)
            sheet.Cell(4, col + 1).Value = Headers[col];
        sheet.Range(4, 1, 4, Headers.Length).Style.Fill.BackgroundColor = XLColor.LightGray;
        sheet.Range(4, 1, 4, Headers.Length).Style.Font.Bold = true;

        for (var index = 0; index < rows.Count; index++)
        {
            var cells = Values(rows[index]);
            for (var col = 0; col < cells.Length; col++)
                sheet.Cell(index + 5, col + 1).Value = cells[col];
            sheet.Cell(index + 5, 1).Value = rows[index].WorkDate.ToDateTime(TimeOnly.MinValue);
            sheet.Cell(index + 5, 1).Style.DateFormat.Format = "dd/mm/yyyy";
        }
        if (rows.Count == 0) sheet.Cell(5, 1).Value = "Không có dữ liệu theo bộ lọc.";
        else sheet.Range(4, 1, rows.Count + 4, Headers.Length).SetAutoFilter();

        int[] widths = [14, 14, 28, 50, 13, 13, 38];
        for (var col = 0; col < widths.Length; col++) sheet.Column(col + 1).Width = widths[col];
        sheet.Column(4).Style.Alignment.WrapText = true;
        sheet.Column(7).Style.Alignment.WrapText = true;
        sheet.SheetView.FreezeRows(4);
        using var stream = new MemoryStream();
        workbook.SaveAs(stream);
        return stream.ToArray();
    }

    private static string[] Values(AdminAttendanceShift row)
    {
        var status = new List<string>();
        if (row.IsOnLeave) status.Add("Nghỉ phép");
        if (row.CheckIn is { } checkIn)
            status.Add(checkIn.Status == "Late" ? $"Đi trễ {checkIn.LateMinutes} phút" : "Đúng giờ");
        if (row.CheckOut?.Status == "EarlyLeave") status.Add("Về sớm");
        if (row.CheckIn?.IsAdjusted == true || row.CheckOut?.IsAdjusted == true) status.Add("Bù công");
        if (status.Count == 0)
            status.Add(row.CheckOut is null ? "Chưa chấm công" : "Chưa ghi nhận vào");

        return [Date(row.WorkDate), row.EmployeeCode, row.EmployeeName,
            $"{row.ShiftName} ({row.StartTime:HH\\:mm}–{row.EndTime:HH\\:mm}) · {row.LocationName}",
            PunchTime(row.CheckIn), PunchTime(row.CheckOut), string.Join(" · ", status)];
    }

    private static string Period(DateOnly from, DateOnly to) => $"{Date(from)} – {Date(to)} · Giờ Việt Nam";
    private static string Date(DateOnly date) => date.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
    private static string PunchTime(AttendancePunch? punch) => punch?.CheckTime.ToOffset(TimeSpan.FromHours(7))
        .ToString("HH:mm", CultureInfo.InvariantCulture) ?? "";
}
