using AttendanceApp.Data;
using AttendanceApp.Reports;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[Route("api/request-types")]
public sealed class RequestTypesController(AttendanceDbContext db)
    : EmployeeCatalogController(db, EmployeeCatalogKind.RequestTypes)
{
    [HttpGet("{id:long:min(1)}/template.pdf")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> DownloadTemplate(long id, [FromServices] AttendanceDbContext context, CancellationToken ct)
    {
        var template = await context.Database.SqlQuery<RequestTemplateData>($"""
            SELECT type_code AS Code, type_name AS Name, deduct_leave AS DeductLeave
            FROM dbo.request_types WHERE id = {id} AND deleted = 0
            """).SingleOrDefaultAsync(ct);
        if (template is null) return NotFound();

        return File(RequestTemplatePdf.Render(template), "application/pdf", $"mau-don-{id}.pdf");
    }
}
