using System.ComponentModel.DataAnnotations;

namespace AttendanceApp.Controllers;

public sealed class CreateEmployeeRequest : EmployeeProfileRequest
{
    [Required(ErrorMessage = "Nhập mã nhân viên.")]
    [StringLength(30, ErrorMessage = "Mã nhân viên tối đa 30 ký tự.")]
    public string EmployeeCode { get; init; } = "";

    [Required(ErrorMessage = "Nhập tên đăng nhập.")]
    [StringLength(50, ErrorMessage = "Tên đăng nhập tối đa 50 ký tự.")]
    public string Username { get; init; } = "";

    [Required(ErrorMessage = "Nhập mật khẩu ban đầu.")]
    [StringLength(128, MinimumLength = 8, ErrorMessage = "Mật khẩu phải có từ 8 đến 128 ký tự.")]
    public string Password { get; init; } = "";
}

public class EmployeeProfileRequest
{
    [Required(ErrorMessage = "Nhập họ và tên.")]
    [StringLength(150, ErrorMessage = "Họ và tên tối đa 150 ký tự.")]
    public string FullName { get; init; } = "";

    [EmailAddress(ErrorMessage = "Email không hợp lệ.")]
    [StringLength(150, ErrorMessage = "Email tối đa 150 ký tự.")]
    public string? Email { get; init; }

    [StringLength(20, ErrorMessage = "Số điện thoại tối đa 20 ký tự.")]
    public string? Phone { get; init; }

    [Range(typeof(long), "1", "9223372036854775807", ErrorMessage = "Chọn phòng ban hợp lệ.")]
    public long? DepartmentId { get; init; }

    [Range(typeof(long), "1", "9223372036854775807", ErrorMessage = "Chọn chức vụ hợp lệ.")]
    public long? PositionId { get; init; }

    [Range(typeof(long), "1", "9223372036854775807", ErrorMessage = "Chọn vai trò.")]
    public long RoleId { get; init; }
}

public sealed record EmployeeCreated(long Id, string EmployeeCode);

public sealed record EmployeeLockRequest([Required] bool? IsLocked);

public sealed class EmployeePasswordRequest
{
    [Required(ErrorMessage = "Nhập mật khẩu mới.")]
    [StringLength(128, MinimumLength = 8, ErrorMessage = "Mật khẩu phải có từ 8 đến 128 ký tự.")]
    public string Password { get; init; } = "";
}
