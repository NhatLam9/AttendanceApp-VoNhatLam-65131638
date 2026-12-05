using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

public sealed class AttendanceDbContext(
    DbContextOptions<AttendanceDbContext> options) : DbContext(options)
{
}