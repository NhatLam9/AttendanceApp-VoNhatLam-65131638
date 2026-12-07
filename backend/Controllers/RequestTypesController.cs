using AttendanceApp.Data;
using Microsoft.AspNetCore.Mvc;

namespace AttendanceApp.Controllers;

[Route("api/request-types")]
public sealed class RequestTypesController(AttendanceDbContext db)
    : EmployeeCatalogController(db, EmployeeCatalogKind.RequestTypes)
{
}
