using System.Globalization;
using ClosedXML.Excel;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace AttendanceApp.Reports;

internal sealed record MonthlyAttendanceRow(int Number, string Code, string Name,
    int StandardDays, int ActualDays, int LeaveDays, long LateMinutes);

internal sealed class MonthlyAttendanceReport(string period, string department, DateOnly exportedOn,
    MonthlyAttendanceRow[] rows)
{
    private const string Title = "TỔNG HỢP CÔNG THÁNG";
    private const string SheetName = "Tổng hợp công tháng";
    private const string Navy = "#103C5C";
    private const string Ink = "#19283F";
    private const string Line = "#C5D2E2";
    private const string Stripe = "#F4F7FA";
    private const string TotalFill = "#EAF0F6";
    private const string Empty = "Không có ca được phân trong kỳ báo cáo.";
    private const string WorkRule =
        "Công chuẩn: ngày có phân ca. Công thực tế: ngày không nghỉ phép có ít nhất một ca đủ IN/OUT theo đúng thứ tự.";
    private const string LeaveRule =
        "Nghỉ phép: ngày có phân ca và đơn đã duyệt. Đi trễ: cộng phút trễ của lượt vào trên các ca không nghỉ phép.";

    private static readonly string[] Headings =
        ["STT", "Mã NV", "Họ tên nhân viên", "Công chuẩn\n(ngày)", "Công thực tế\n(ngày)",
            "Nghỉ phép\n(ngày)", "Đi trễ\n(phút)", "Ghi chú"];
    private static readonly (string Role, string Hint)[] Signatures =
        [("Người lập bảng", "(Ký và ghi rõ họ tên)"), ("Phụ trách Nhân sự", "(Ký và ghi rõ họ tên)"),
            ("Giám đốc / Kế toán lương", "(Ký duyệt chốt công)")];

    private string ScopeText => $"Đơn vị / Bộ phận: {department}";
    private string ExportText => $"Ngày xuất báo cáo: {exportedOn.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture)}";
    private const string StatusText = "Trạng thái: Tạm tính";
    private string TotalLabel => $"Tổng cộng ({rows.Length} nhân sự)";
    private long[] Totals => [rows.Sum(row => (long)row.StandardDays), rows.Sum(row => (long)row.ActualDays),
        rows.Sum(row => (long)row.LeaveDays), rows.Sum(row => row.LateMinutes)];

    public byte[] Pdf() => Document.Create(doc => doc.Page(page =>
    {
        page.Size(PageSizes.A4.Landscape());
        page.MarginHorizontal(50);
        page.MarginVertical(34);
        page.DefaultTextStyle(style => style.FontSize(10).FontColor(Ink));
        page.Header().PaddingBottom(11).Column(column =>
        {
            column.Spacing(8);
            column.Item().Text(Title).Bold().FontColor(Navy).FontSize(19);
            column.Item().Text($"Kỳ báo cáo: {period} (UTC+7)");
            column.Item().Row(row =>
            {
                row.Spacing(10);
                row.RelativeItem().Text(ScopeText);
                row.RelativeItem().Text(ExportText);
                row.RelativeItem().Text(StatusText);
            });
            column.Item().LineHorizontal(1).LineColor(Navy);
        });
        page.Content().Column(column =>
        {
            column.Spacing(11);
            column.Item().Background(Stripe).BorderLeft(3).BorderColor(Navy).Padding(9).Column(rules =>
            {
                rules.Spacing(4);
                rules.Item().Text(WorkRule).FontSize(9);
                rules.Item().Text(LeaveRule).FontSize(9);
            });
            column.Item().Table(table =>
            {
                table.ColumnsDefinition(columns =>
                {
                    foreach (var width in new[] { .5f, .9f, 2f, 1f, 1.08f, 1f, .83f, 1f })
                        columns.RelativeColumn(width);
                });
                table.Header(header =>
                {
                    foreach (var heading in Headings)
                        header.Cell().Background(Navy).Padding(8).AlignCenter().AlignMiddle()
                            .Text(heading).Bold().FontColor(Colors.White);
                });
                if (rows.Length == 0)
                    Cell(table.Cell().ColumnSpan((uint)Headings.Length), Colors.White).Text(Empty);

                foreach (var row in rows)
                {
                    var fill = row.Number % 2 == 0 ? Stripe : "#FFFFFF";
                    Cell(table.Cell(), fill).AlignCenter().Text(row.Number.ToString(CultureInfo.InvariantCulture));
                    Cell(table.Cell(), fill).Text(row.Code);
                    Cell(table.Cell(), fill).Text(row.Name);
                    foreach (var value in new long[] { row.StandardDays, row.ActualDays, row.LeaveDays, row.LateMinutes })
                        Cell(table.Cell(), fill).AlignRight().Text(value.ToString(CultureInfo.InvariantCulture));
                    Cell(table.Cell(), fill).Text("");
                }
                Cell(table.Cell().ColumnSpan(3), TotalFill).AlignCenter().Text(TotalLabel).Bold();
                foreach (var total in Totals)
                    Cell(table.Cell(), TotalFill).AlignRight().Text(total.ToString(CultureInfo.InvariantCulture)).Bold();
                Cell(table.Cell(), TotalFill).Text("");
            });
            column.Item().ShowEntire().PaddingTop(10).Row(row =>
            {
                foreach (var (role, hint) in Signatures)
                    row.RelativeItem().AlignCenter().Column(signature =>
                    {
                        signature.Item().Text(role).Bold().FontColor(Navy);
                        signature.Item().PaddingTop(4).Text(hint).Italic().FontSize(9);
                        signature.Item().Height(36);
                    });
            });
        });
        page.Footer().BorderTop(0.5f).BorderColor(Line).PaddingTop(8).Row(row =>
        {
            row.RelativeItem().Text($"{SheetName} ({period})").FontSize(8);
            row.AutoItem().Text(text =>
            {
                text.DefaultTextStyle(style => style.FontSize(8));
                text.Span("Trang ");
                text.CurrentPageNumber();
                text.Span(" / ");
                text.TotalPages();
            });
        });
    })).GeneratePdf();

    public void AddWorksheet(XLWorkbook workbook)
    {
        var sheet = workbook.AddWorksheet(SheetName);
        var lastColumn = Headings.Length;
        sheet.Range(1, 1, 1, lastColumn).Merge().FirstCell().Value = Title;
        sheet.Cell(1, 1).Style.Font.Bold = true;
        sheet.Cell(1, 1).Style.Font.FontSize = 19;
        sheet.Cell(1, 1).Style.Font.FontColor = XLColor.FromHtml(Navy);
        sheet.Row(1).Height = 27;
        sheet.Range(2, 1, 2, lastColumn).Merge().FirstCell().Value = $"Kỳ báo cáo: {period} (UTC+7)";
        sheet.Range(3, 1, 3, 3).Merge().FirstCell().Value = ScopeText;
        sheet.Range(3, 4, 3, 5).Merge().FirstCell().Value = ExportText;
        sheet.Range(3, 6, 3, lastColumn).Merge().FirstCell().Value = StatusText;
        sheet.Range(5, 1, 5, lastColumn).Merge().FirstCell().Value = WorkRule;
        sheet.Range(6, 1, 6, lastColumn).Merge().FirstCell().Value = LeaveRule;
        sheet.Range(5, 1, 6, lastColumn).Style.Fill.BackgroundColor = XLColor.FromHtml(Stripe);
        sheet.Range(3, 1, 6, lastColumn).Style.Alignment.WrapText = true;
        sheet.Rows(3, 6).Height = 29;

        const int headerRow = 8;
        for (var column = 1; column <= lastColumn; column++)
            sheet.Cell(headerRow, column).Value = Headings[column - 1];
        var header = sheet.Range(headerRow, 1, headerRow, lastColumn);
        header.Style.Font.Bold = true;
        header.Style.Font.FontColor = XLColor.White;
        header.Style.Fill.BackgroundColor = XLColor.FromHtml(Navy);
        header.Style.Alignment.WrapText = true;
        header.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
        sheet.Row(headerRow).Height = 34;

        var index = headerRow + 1;
        foreach (var row in rows)
        {
            sheet.Cell(index, 1).Value = row.Number;
            sheet.Cell(index, 2).Value = row.Code;
            sheet.Cell(index, 3).Value = row.Name;
            sheet.Cell(index, 4).Value = row.StandardDays;
            sheet.Cell(index, 5).Value = row.ActualDays;
            sheet.Cell(index, 6).Value = row.LeaveDays;
            sheet.Cell(index, 7).Value = row.LateMinutes;
            if (row.Number % 2 == 0)
                sheet.Range(index, 1, index, lastColumn).Style.Fill.BackgroundColor = XLColor.FromHtml(Stripe);
            index++;
        }
        if (rows.Length == 0)
        {
            sheet.Range(index, 1, index, lastColumn).Merge().FirstCell().Value = Empty;
            index++;
        }
        else
            sheet.Range(headerRow, 1, index - 1, lastColumn).SetAutoFilter();

        sheet.Range(index, 1, index, 3).Merge().FirstCell().Value = TotalLabel;
        var totals = Totals;
        for (var i = 0; i < totals.Length; i++)
            sheet.Cell(index, i + 4).Value = totals[i];
        var totalRow = sheet.Range(index, 1, index, lastColumn);
        totalRow.Style.Font.Bold = true;
        totalRow.Style.Fill.BackgroundColor = XLColor.FromHtml(TotalFill);
        totalRow.Style.Border.TopBorder = XLBorderStyleValues.Thin;
        var grid = sheet.Range(headerRow + 1, 1, index, lastColumn);
        grid.Style.Border.InsideBorder = XLBorderStyleValues.Thin;
        grid.Style.Border.InsideBorderColor = XLColor.FromHtml(Line);
        grid.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
        grid.Style.Border.OutsideBorderColor = XLColor.FromHtml(Line);

        int[] signatureColumns = [1, 4, 6, lastColumn + 1];
        for (var i = 0; i < Signatures.Length; i++)
        {
            var (role, hint) = Signatures[i];
            var signature = sheet.Range(index + 3, signatureColumns[i], index + 3, signatureColumns[i + 1] - 1);
            signature.Merge().FirstCell().Value = role;
            signature.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            signature.Style.Font.Bold = true;
            var caption = sheet.Range(index + 4, signatureColumns[i], index + 4, signatureColumns[i + 1] - 1);
            caption.Merge().FirstCell().Value = hint;
            caption.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            caption.Style.Font.Italic = true;
        }

        double[] widths = [7, 14, 30, 17, 17, 15, 14, 18];
        for (var i = 0; i < widths.Length; i++)
            sheet.Column(i + 1).Width = widths[i];
        sheet.SheetView.Freeze(headerRow, 3);
        sheet.PageSetup.PageOrientation = XLPageOrientation.Landscape;
        sheet.PageSetup.PaperSize = XLPaperSize.A4Paper;
        sheet.PageSetup.SetRowsToRepeatAtTop(headerRow, headerRow);
        sheet.PageSetup.FitToPages(1, 0);
    }

    private static IContainer Cell(IContainer container, string fill) =>
        container.Background(fill).Border(0.5f).BorderColor(Line).Padding(7).AlignMiddle();
}
