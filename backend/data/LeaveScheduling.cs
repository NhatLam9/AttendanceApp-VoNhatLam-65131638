using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

internal static class LeaveScheduling
{
    internal static Task<LeaveType?> FindTypeAsync(AttendanceDbContext db, CancellationToken ct) =>
        db.Database.SqlQuery<LeaveType>($"""
            SELECT id AS Id, deduct_leave AS DeductLeave
            FROM dbo.request_types WHERE type_code = N'LEAVE' AND deleted = 0
            """).SingleOrDefaultAsync(ct);

    internal static Task<int> CountDaysAsync(
        AttendanceDbContext db, long employeeId, DateOnly from, DateOnly to, CancellationToken ct) =>
        db.Database.SqlQuery<int>($"""
            SELECT COUNT(DISTINCT a.work_date) AS [Value]
            FROM dbo.shift_assignments AS a
            JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
            JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
            WHERE a.employee_id = {employeeId} AND a.deleted = 0
              AND a.work_date BETWEEN {from} AND {to}
            """).SingleAsync(ct);

    internal static Task<bool> HasOverlapAsync(AttendanceDbContext db, long employeeId,
        long typeId, DateOnly from, DateOnly to, CancellationToken ct) =>
        db.Database.SqlQuery<long>($"""
            SELECT id AS [Value]
            FROM dbo.requests
            WHERE employee_id = {employeeId} AND request_type_id = {typeId} AND deleted = 0
              AND status IN ('Pending', 'Approved') AND from_date <= {to} AND to_date >= {from}
            """).AnyAsync(ct);

    internal static Task<bool> HasPunchesAsync(
        AttendanceDbContext db, long employeeId, DateOnly from, DateOnly to, CancellationToken ct) =>
        db.Database.SqlQuery<long>($"""
            SELECT al.id AS [Value]
            FROM dbo.attendance_logs AS al
            LEFT JOIN dbo.shift_assignments AS a ON a.id = al.shift_assignment_id
            WHERE al.employee_id = {employeeId} AND al.deleted = 0
              AND COALESCE(a.work_date, CAST(DATEADD(HOUR, 7, al.check_time) AS date)) BETWEEN {from} AND {to}
            """).AnyAsync(ct);

    internal sealed record LeaveType(long Id, bool DeductLeave);
}
