using AttendanceApp.Data;
using Microsoft.AspNetCore.Mvc;

namespace AttendanceApp.Controllers;

[Route("api/positions")]
public sealed class PositionsController(AttendanceDbContext db)
    : EmployeeCatalogController(db, EmployeeCatalogKind.Positions)
{
}
