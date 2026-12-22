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

public class PagedRequestHistoryQuery : RequestHistoryQuery
{
    [Range(1, int.MaxValue)] public int Page { get; init; } = 1;
    [Range(1, 100)] public int PageSize { get; init; } = 20;
}

public sealed class ReviewRequestQuery : PagedRequestHistoryQuery
{
    [Range(typeof(long), "1", "9223372036854775807")] public long? DepartmentId { get; init; }
}
