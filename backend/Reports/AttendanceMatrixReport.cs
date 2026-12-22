using System.Globalization;
using AttendanceApp.Controllers;
using ClosedXML.Excel;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal sealed class AttendanceMatrixReport
{
    private const string LeaveColor = "#FFF2C6";
    private const string MissingColor = "#FCE0E0";
    private const string PendingColor = "#EEF3F8";
    private const string HeaderColor = "#E3EDF7";
    private const string BorderColor = "#D6E0EB";
    private const string Title = "Tổng hợp lịch sử chấm công IN/OUT";
    private const string Empty = "Không có ca được phân trong kỳ báo cáo.";
    private const string Legend = "Vàng nhạt: nghỉ phép đã duyệt  •  Đỏ nhạt: ca đã kết thúc và thiếu IN/OUT  •  Ô trống: không có ca";
    private static readonly string[] EmployeeHeadings = ["STT", "Mã NV", "Họ tên nhân viên"];
    private static readonly string[] Weekdays = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"];

    private readonly Employee[] employees;
    private readonly DateOnly[] dates;
    private readonly DateTime localNow;
    private readonly string period;
    private readonly string? department;

    public AttendanceMatrixReport(IReadOnlyList<AdminAttendanceShift> rows, DateOnly from, DateOnly to, DateTimeOffset now, string? department)
    {
        this.department = department;
        localNow = now.DateTime;
        period = $"{Date(from)} – {Date(to)} · Giờ Việt Nam";
        dates = Enumerable.Range(0, to.DayNumber - from.DayNumber + 1).Select(from.AddDays).ToArray();
        employees = rows.GroupBy(row => (row.EmployeeId, row.EmployeeCode, row.EmployeeName))
            .OrderBy(group => group.Key.EmployeeCode, StringComparer.OrdinalIgnoreCase).ThenBy(group => group.Key.EmployeeId)
            .Select((group, index) => new Employee(index + 1, group.Key.EmployeeCode, group.Key.EmployeeName,
                group.GroupBy(row => row.WorkDate).ToDictionary(day => day.Key,
                    day => day.OrderBy(row => row.StartTime).ThenBy(row => row.Id).ToArray())))
            .ToArray();
    }

    public byte[] Excel(MonthlyAttendanceReport? monthlySummary)
    {
        using var workbook = new XLWorkbook();
        var sheet = workbook.AddWorksheet("Lịch sử IN-OUT");
        var columnCount = EmployeeHeadings.Length + dates.Length;
        sheet.Range(1, 1, 1, columnCount).Merge().FirstCell().Value = Title;
        sheet.Cell(1, 1).Style.Font.Bold = true;
        sheet.Cell(1, 1).Style.Font.FontSize = 16;
        sheet.Row(1).Height = 24;
        var periodRow = sheet.Range(2, 1, 2, columnCount).Merge();
        periodRow.FirstCell().Value = department is null ? period : $"{period} · Phòng ban: {department}";
        if (department is not null)
        {
            periodRow.Style.Alignment.WrapText = true;
            sheet.Row(2).Height = 30;
        }
        sheet.Range(3, 1, 3, columnCount).Merge().FirstCell().Value = Legend;
        sheet.Row(4).Height = 31;
        var column = 1;
        foreach (var heading in Headings(dates)) sheet.Cell(4, column++).Value = heading;
        var headers = sheet.Range(4, 1, 4, columnCount);
        headers.Style.Font.Bold = true;
        headers.Style.Fill.BackgroundColor = XLColor.FromHtml(HeaderColor);

        var rowNumber = 5;
        foreach (var employee in employees)
        {
            var totalRows = employee.RowCount(dates);
            var firstRow = rowNumber;
            for (var index = 0; index < totalRows; index++, rowNumber++)
            {
                var values = dates.Select(date => Cell(employee.ShiftsByDay.GetValueOrDefault(date)?.ElementAtOrDefault(index))).ToArray();
                for (var day = 0; day < values.Length; day++)
                {
                    var cell = sheet.Cell(rowNumber, day + 4);
                    cell.Value = values[day].Value;
                    if (values[day].Fill is { } fill) cell.Style.Fill.BackgroundColor = XLColor.FromHtml(fill);
                }
                var lines = values.Max(value => value.Value.Count(character => character == '\n'));
                sheet.Row(rowNumber).Height = Math.Max(24, (lines + 1) * 15);
            }

            if (totalRows > 1)
                for (var col = 1; col <= EmployeeHeadings.Length; col++)
                    sheet.Range(firstRow, col, rowNumber - 1, col).Merge();

            sheet.Cell(firstRow, 1).Value = employee.Number;
            sheet.Cell(firstRow, 2).Value = employee.Code;
            sheet.Cell(firstRow, 3).Value = employee.Name;
        }
        if (employees.Length == 0)
        {
            sheet.Range(rowNumber, 1, rowNumber, columnCount).Merge().FirstCell().Value = Empty;
            rowNumber++;
        }

        var grid = sheet.Range(4, 1, rowNumber - 1, columnCount);
        grid.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
        grid.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
        grid.Style.Alignment.WrapText = true;
        grid.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
        grid.Style.Border.InsideBorderColor = XLColor.FromHtml(BorderColor);
        grid.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
        grid.Style.Border.OutsideBorderColor = XLColor.FromHtml(BorderColor);
        sheet.Range(5, 3, rowNumber - 1, 3).Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Left;
        sheet.Column(1).Width = 7;
        sheet.Column(2).Width = 14;
        sheet.Column(3).Width = 29;
        sheet.Columns(4, columnCount).Width = 19;
        sheet.SheetView.Freeze(4, EmployeeHeadings.Length);

        monthlySummary?.AddWorksheet(workbook);

        using var stream = new MemoryStream();
        workbook.SaveAs(stream);
        return stream.ToArray();
    }

    public MonthlyAttendanceReport MonthlySummary(string department)
    {
        var totals = employees.Select(employee =>
        {
            var days = employee.ShiftsByDay.Values;
            return new MonthlyAttendanceRow(
                employee.Number, employee.Code, employee.Name, days.Count,
                days.Count(day => day.Any(WorkedShift)), days.Count(day => day.Any(shift => shift.IsOnLeave)),
                days.SelectMany(day => day)
                    .Where(shift => !shift.IsOnLeave && shift.CheckIn?.Status == "Late")
                    .Sum(shift => (long)shift.CheckIn!.LateMinutes));
        }).ToArray();
        return new MonthlyAttendanceReport(period, department, DateOnly.FromDateTime(localNow), totals);
    }

    private static bool WorkedShift(AdminAttendanceShift shift) => !shift.IsOnLeave
        && shift.CheckIn is { } checkIn && shift.CheckOut is { } checkOut
        && checkIn.CheckTime < checkOut.CheckTime;

    public byte[] Pdf() => Document.Create(document =>
    {
        foreach (var slice in dates.Chunk(7))
        {
            document.Page(page =>
            {
                page.Size(PageSizes.A4.Landscape());
                page.Margin(22);
                page.DefaultTextStyle(style => style.FontSize(8.5f));
                page.Header().PaddingBottom(10).Column(column =>
                {
                    column.Item().Text(Title).Bold().FontSize(16);
                    column.Item().Text(period);
                    if (department is not null) column.Item().Text($"Phòng ban: {department}");
                    column.Item().Text($"Cột ngày {Date(slice[0])} – {Date(slice[^1])}");
                    column.Item().Text(Legend).FontSize(8);
                });
                page.Content().Table(table =>
                {
                    table.ColumnsDefinition(columns =>
                    {
                        columns.ConstantColumn(27);
                        columns.ConstantColumn(58);
                        columns.ConstantColumn(115);
                        foreach (var _ in slice) columns.RelativeColumn();
                    });
                    table.Header(header =>
                    {
                        foreach (var heading in Headings(slice))
                            PdfCell(header.Cell(), HeaderColor).AlignCenter().Text(heading).Bold();
                    });

                    if (employees.Length == 0)
                        PdfCell(table.Cell().ColumnSpan((uint)(slice.Length + EmployeeHeadings.Length)), null).Text(Empty);

                    foreach (var employee in employees)
                    {
                        var totalRows = employee.RowCount(slice);
                        for (var index = 0; index < totalRows; index++)
                        {
                            PdfCell(table.Cell(), null).Text(index == 0 ? employee.Number.ToString(CultureInfo.InvariantCulture) : "");
                            PdfCell(table.Cell(), null).Text(index == 0 ? employee.Code : "");
                            PdfCell(table.Cell(), null).Text(index == 0 ? employee.Name : "");
                            foreach (var date in slice)
                            {
                                var cell = Cell(employee.ShiftsByDay.GetValueOrDefault(date)?.ElementAtOrDefault(index));
                                PdfCell(table.Cell(), cell.Fill).AlignCenter().Text(cell.Value);
                            }
                        }
                    }
                });
                page.Footer().AlignRight().Text(text =>
                {
                    text.Span("Trang ");
                    text.CurrentPageNumber();
                    text.Span(" / ");
                    text.TotalPages();
                });
            });
        }
    }).GeneratePdf();

    private ShiftCell Cell(AdminAttendanceShift? row)
    {
        if (row is null) return new("", null);
        var lines = new List<string> { row.ShiftName, $"IN {Punch(row.CheckIn)}", $"OUT {Punch(row.CheckOut)}" };
        if (row.IsOnLeave)
        {
            lines.Add("Nghỉ phép");
            return new(string.Join('\n', lines), LeaveColor);
        }

        if (row.CheckIn is not null && row.CheckOut is not null)
            return new(string.Join('\n', lines), null);

        if (localNow < row.WorkDate.ToDateTime(row.EndTime))
        {
            lines.Add(localNow < row.WorkDate.ToDateTime(row.StartTime) ? "Sắp tới" : "Chưa hết ca");
            return new(string.Join('\n', lines), PendingColor);
        }

        lines.Add(row.CheckIn is null
            ? row.CheckOut is null ? "Thiếu IN/OUT" : "Thiếu IN"
            : "Thiếu OUT");
        return new(string.Join('\n', lines), MissingColor);
    }

    private static IEnumerable<string> Headings(DateOnly[] days) =>
        EmployeeHeadings.Concat(days.Select(day => $"{Weekdays[(int)day.DayOfWeek]}\n{day:dd/MM}"));

    private static IContainer PdfCell(IContainer container, string? fill) =>
        container.Border(0.5f).BorderColor(BorderColor).Background(fill ?? Colors.White).Padding(4);

    private static string Date(DateOnly date) => date.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
    private static string Punch(AttendancePunch? punch) => punch is null ? "—" :
        punch.CheckTime.ToOffset(TimeSpan.FromHours(7)).ToString("HH:mm", CultureInfo.InvariantCulture)
            + (punch.IsAdjusted ? " (Bù)" : "");

    private sealed record Employee(int Number, string Code, string Name, Dictionary<DateOnly, AdminAttendanceShift[]> ShiftsByDay)
    {
        public int RowCount(DateOnly[] days) => Math.Max(1, days.Max(day => ShiftsByDay.GetValueOrDefault(day)?.Length ?? 0));
    }

    private readonly record struct ShiftCell(string Value, string? Fill);
}
