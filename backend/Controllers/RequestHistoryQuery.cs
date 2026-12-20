using System.ComponentModel.DataAnnotations;

namespace AttendanceApp.Controllers;

public class RequestHistoryQuery : IValidatableObject
{
    [StringLength(150)] public string? Keyword { get; init; }
    [AllowedValues("Pending", "Approved", "Rejected", "Cancelled", null)] public string? Status { get; init; }
    public DateOnly? From { get; init; }
    public DateOnly? To { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (From is DateOnly from && To is DateOnly to && from > to)
            yield return new ValidationResult("Ngày bắt đầu phải trước hoặc bằng ngày kết thúc.", [nameof(To)]);
    }
}
