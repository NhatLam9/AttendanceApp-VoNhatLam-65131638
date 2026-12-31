using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;

namespace AttendanceApp.Auth;

internal static class WebPermissions
{
    public const string Claim = "web_permission";
    public const string Dashboard = "dashboard.view";
    public const string AllDepartments = "departments.all";
    public const string Employees = "employees.manage";
    public const string Catalog = "catalog.manage";
    public const string Configuration = "configuration.manage";
    public const string Assignments = "assignments.view";
    public const string EditAssignments = "assignments.manage";
    public const string Attendance = "attendance.view";
    public const string ExportAttendance = "attendance.export";
    public const string Leave = "leave.view";
    public const string ReviewLeave = "leave.review";
    public const string ManageLeave = "leave.manage";
    public const string Explanations = "explanations.view";
    public const string ReviewExplanations = "explanations.review";
    public const string Audit = "audit.view";
    public const string ManagePermissions = "permissions.manage";
    public const string FilterOptions = "web.filter-options";

    public static readonly IReadOnlyList<Grant> CatalogEntries =
    [
        new(Dashboard, "Tổng quan", "Xem"),
        new(AllDepartments, "Phạm vi dữ liệu", "Tất cả phòng ban"),
        new(Employees, "Nhân sự", "Quản lý tài khoản và gán vai trò", true),
        new(Catalog, "Danh mục", "Quản lý", Requires: AllDepartments),
        new(Configuration, "Cấu hình ca và điểm chấm công", "Quản lý và phát QR", Requires: AllDepartments),
        new(Assignments, "Phân ca", "Xem"),
        new(EditAssignments, "Phân ca", "Thêm, sửa, xóa", Requires: Assignments),
        new(Attendance, "Lịch sử ghi nhận", "Xem"),
        new(ExportAttendance, "Lịch sử ghi nhận", "Xuất báo cáo", Requires: Attendance),
        new(Leave, "Đơn nghỉ phép", "Xem"),
        new(ReviewLeave, "Đơn nghỉ phép", "Duyệt, từ chối", Requires: Leave),
        new(ManageLeave, "Đơn nghỉ phép", "Cấp quỹ và cho nghỉ trực tiếp", Requires: Leave),
        new(Explanations, "Đơn giải trình", "Xem"),
        new(ReviewExplanations, "Đơn giải trình", "Duyệt, từ chối", Requires: Explanations),
        new(Audit, "Nhật ký hệ thống", "Xem", Requires: AllDepartments),
        new(ManagePermissions, "Phân quyền", "Quản lý vai trò và quyền", true)
    ];

    private static readonly string[] ManagerDefaults =
    [
        Dashboard, Assignments, EditAssignments, Attendance, ExportAttendance, Leave, ReviewLeave,
        Explanations, ReviewExplanations
    ];

    public static string[] Resolve(string role, string? stored)
    {
        if (role == "ADMIN") return CatalogEntries.Select(grant => grant.Key).ToArray();

        string[]? requested;
        try
        {
            requested = stored is null ? role switch
            {
                "MANAGER" => ManagerDefaults,
                "HR" => [.. ManagerDefaults, AllDepartments, Audit],
                _ => []
            } : JsonSerializer.Deserialize<string[]>(stored);
        }
        catch (JsonException)
        {
            return [];
        }

        var keys = (requested ?? []).ToHashSet(StringComparer.Ordinal);
        return CatalogEntries.Where(grant => !grant.AdminOnly && keys.Contains(grant.Key)
                && (grant.Requires is null || keys.Contains(grant.Requires)))
            .Select(grant => grant.Key).ToArray();
    }

    public static bool Has(ClaimsPrincipal user, string key) => user.HasClaim(Claim, key);

    public static void AddPolicies(AuthorizationOptions options)
    {
        foreach (var grant in CatalogEntries)
        {
            options.AddPolicy(grant.Key, policy =>
            {
                policy.RequireClaim(Claim, grant.Key);
                if (grant.Requires is not null) policy.RequireClaim(Claim, grant.Requires);
            });
        }

        options.AddPolicy(FilterOptions, policy => policy.RequireAssertion(context =>
            Has(context.User, Assignments) || Has(context.User, Attendance) ||
            Has(context.User, Leave) || Has(context.User, Explanations)));
    }

    internal sealed record Grant(string Key, string Function, string Action, bool AdminOnly = false,
        string? Requires = null);
}

internal sealed record SessionWebAccess(long Id, string? WebPermissions);
