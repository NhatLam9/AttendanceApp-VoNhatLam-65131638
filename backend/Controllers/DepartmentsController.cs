using AttendanceApp.Data;
using Microsoft.AspNetCore.Mvc;

namespace AttendanceApp.Controllers;

[Route("api/departments")]
public sealed class DepartmentsController(AttendanceDbContext db)
    : EmployeeCatalogController(db, EmployeeCatalogKind.Departments)
{
}
