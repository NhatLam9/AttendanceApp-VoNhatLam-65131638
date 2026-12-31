using System.Text.Json;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

internal sealed record LeaveQuotaLedger(
    long Id, decimal UsedDays, decimal[] Grants, decimal[] Approved, decimal[] Pending)
{
    internal const int MonthsInYear = 12;

    private decimal OpeningUsed => Math.Max(0, UsedDays - Approved.Sum());

    public decimal GrantedThrough(int month) => Grants.Take(month).Sum();
    public decimal UsedThrough(int month) => OpeningUsed + Approved.Take(month).Sum();
    public decimal PendingThrough(int month) => Pending.Take(month).Sum();

    // A new request must fit both its own month and commitments already made for later months.
    public decimal AvailableFrom(int month) => Enumerable.Range(month, MonthsInYear - month + 1)
        .Min(period => GrantedThrough(period) - UsedThrough(period) - PendingThrough(period));

    public static async Task<LeaveQuotaLedger?> LoadAsync(
        AttendanceDbContext db, long employeeId, int year, CancellationToken ct)
    {
        var balance = await db.Database.SqlQuery<BalanceRow>($"""
            SELECT id AS Id, total_days AS TotalDays, used_days AS UsedDays, monthly_grants AS MonthlyGrants
            FROM dbo.leave_balances
            WHERE employee_id = {employeeId} AND balance_year = {year} AND deleted = 0
            """).SingleOrDefaultAsync(ct);
        if (balance is null) return null;

        var grants = new decimal[MonthsInYear];
        if (balance.MonthlyGrants is null)
        {
            // Existing annual allowances remain available from January.
            grants[0] = balance.TotalDays;
        }
        else
        {
            grants = JsonSerializer.Deserialize<decimal[]>(balance.MonthlyGrants)
                ?? throw new InvalidOperationException("Dữ liệu quỹ phép theo tháng không hợp lệ.");
        }

        if (grants.Length != MonthsInYear || grants.Any(days => days < 0))
            throw new InvalidOperationException("Dữ liệu quỹ phép theo tháng không hợp lệ.");

        var start = new DateOnly(year, 1, 1);
        var end = new DateOnly(year, 12, 31);
        var usage = await db.Database.SqlQuery<UsageRow>($"""
            SELECT MONTH(r.from_date) AS Month, r.status AS Status, SUM(r.leave_days) AS Days
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id AND t.type_code = N'LEAVE' AND t.deduct_leave = 1
            WHERE r.employee_id = {employeeId} AND r.deleted = 0 AND r.status IN ('Pending', 'Approved')
              AND r.from_date BETWEEN {start} AND {end}
            GROUP BY MONTH(r.from_date), r.status
            """).ToListAsync(ct);
        var approved = new decimal[MonthsInYear];
        var pending = new decimal[MonthsInYear];
        foreach (var row in usage)
            (row.Status == "Approved" ? approved : pending)[row.Month - 1] = row.Days;

        return new LeaveQuotaLedger(balance.Id, balance.UsedDays, grants, approved, pending);
    }

    private sealed record BalanceRow(long Id, decimal TotalDays, decimal UsedDays, string? MonthlyGrants);
    private sealed record UsageRow(int Month, string Status, decimal Days);
}
