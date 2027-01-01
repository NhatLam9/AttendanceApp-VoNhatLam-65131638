namespace AttendanceApp.Controllers;

public sealed record RequiredEmployeePosition(string Code, string Name)
{
    private static readonly RequiredEmployeePosition Manager = new("MANAGER", "Trưởng phòng");
    private static readonly RequiredEmployeePosition Staff = new("STAFF", "Nhân viên");

    public static RequiredEmployeePosition? ForRole(string? roleCode) => roleCode?.ToUpperInvariant() switch
    {
        "MANAGER" => Manager,
        "EMPLOYEE" => Staff,
        _ => null,
    };

    internal static RequiredEmployeePosition? ForCode(string? positionCode) => positionCode?.ToUpperInvariant() switch
    {
        "MANAGER" => Manager,
        "STAFF" => Staff,
        _ => null,
    };
}
