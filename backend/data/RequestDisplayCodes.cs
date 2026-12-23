using System.Globalization;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

internal static class RequestDisplayCodes
{
    internal static async Task<(string Code, DateTime CreatedUtc)> CreateAsync(
        AttendanceDbContext db, string prefix, CancellationToken ct)
    {
        // Materialize directly. SQL Server allows NEXT VALUE FOR in a top-level SELECT.
        var rows = await db.Database.SqlQueryRaw<RequestNumber>("""
            SELECT NEXT VALUE FOR dbo.RequestDisplayCodeSequence AS Serial,
                   CAST(SYSUTCDATETIME() AS datetime2(3)) AS CreatedUtc
            """).ToListAsync(ct);
        var row = rows.Single();
        var code = string.Create(CultureInfo.InvariantCulture, $"{prefix}-{row.CreatedUtc.AddHours(7):yyMMdd}-{row.Serial:D4}");
        return (code, row.CreatedUtc);
    }

    private sealed record RequestNumber(long Serial, DateTime CreatedUtc);
}
