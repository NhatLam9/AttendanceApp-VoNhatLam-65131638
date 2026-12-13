using System.ComponentModel.DataAnnotations;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[Route("api/shifts")]
public sealed class ShiftsController(AttendanceDbContext db)
    : WorkConfigurationController<ShiftInput, ShiftItem>(db)
{
    private protected override AuditedTable AuditTable => AuditedTable.Shifts;
    protected override string DuplicateMessage => "Mã ca làm việc đã tồn tại.";
    protected override string InUseMessage => "Ca làm việc đã được dùng để phân ca nên không thể xóa.";

    protected override IOrderedQueryable<ShiftItem> Search(string? keyword)
    {
        var shifts = Db.Database.SqlQueryRaw<ShiftItem>("""
            SELECT s.id AS Id, s.shift_code AS Code, s.shift_name AS Name, s.start_time AS StartTime,
                   s.end_time AS EndTime, s.late_grace_min AS LateGraceMin,
                   s.early_leave_grace_min AS EarlyLeaveGraceMin,
                   (SELECT COUNT(*) FROM dbo.shift_assignments AS a WHERE a.shift_id = s.id AND a.deleted = 0) AS AssignmentCount
            FROM dbo.shifts AS s WHERE s.deleted = 0
            """);
        if (!string.IsNullOrEmpty(keyword))
            shifts = shifts.Where(s => s.Code.Contains(keyword) || s.Name.Contains(keyword));
        return shifts.OrderBy(s => s.Code).ThenBy(s => s.Id);
    }

    protected override FormattableString Insert(ShiftInput input, long actor) => $"""
        INSERT INTO dbo.shifts (shift_code, shift_name, start_time, end_time, late_grace_min, early_leave_grace_min,
                                created_user, updated_user)
        OUTPUT INSERTED.id AS [Value]
        VALUES ({input.Code.Trim()}, {input.Name.Trim()}, {input.StartTime}, {input.EndTime},
                {input.LateGraceMin}, {input.EarlyLeaveGraceMin}, {actor}, {actor})
        """;

    protected override FormattableString Edit(long id, ShiftInput input, long actor) => $"""
        UPDATE dbo.shifts
        SET shift_code = {input.Code.Trim()}, shift_name = {input.Name.Trim()},
            start_time = {input.StartTime}, end_time = {input.EndTime}, late_grace_min = {input.LateGraceMin},
            early_leave_grace_min = {input.EarlyLeaveGraceMin}, updated_user = {actor}, updated_date = SYSUTCDATETIME()
        WHERE id = {id} AND deleted = 0
        """;

    protected override FormattableString DeleteUnused(long id, long actor) => $"""
        UPDATE dbo.shifts SET deleted = 1, updated_user = {actor}, updated_date = SYSUTCDATETIME()
        WHERE id = {id} AND deleted = 0
          AND NOT EXISTS (SELECT 1 FROM dbo.shift_assignments WHERE shift_id = {id})
        """;

    protected override FormattableString FindActive(long id) =>
        $"SELECT id AS [Value] FROM dbo.shifts WHERE id = {id} AND deleted = 0";
}

public sealed class ShiftInput : IValidatableObject
{
    [Required, StringLength(30)] public string Code { get; init; } = "";
    [Required, StringLength(100)] public string Name { get; init; } = "";
    [Required] public TimeOnly? StartTime { get; init; }
    [Required] public TimeOnly? EndTime { get; init; }
    [Range(0, int.MaxValue)] public int LateGraceMin { get; init; }
    [Range(0, int.MaxValue)] public int EarlyLeaveGraceMin { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (StartTime is TimeOnly start && EndTime is TimeOnly end && end <= start)
        {
            yield return new ValidationResult("Giờ kết thúc phải sau giờ bắt đầu trong cùng ngày.", [nameof(EndTime)]);
        }
        if ((StartTime?.Ticks ?? 0) % TimeSpan.TicksPerSecond != 0 ||
            (EndTime?.Ticks ?? 0) % TimeSpan.TicksPerSecond != 0)
        {
            yield return new ValidationResult("Giờ của ca làm việc chỉ được nhập chính xác đến giây.",
                [nameof(StartTime), nameof(EndTime)]);
        }
    }
}

public sealed record ShiftItem(long Id, string Code, string Name, TimeOnly StartTime, TimeOnly EndTime,
    int LateGraceMin, int EarlyLeaveGraceMin, int AssignmentCount);
