using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using AttendanceApp.Controllers;
using Xunit;

namespace backend.Tests;

public class CreateLeaveRequestValidationTests
{
    private static List<ValidationResult> Validate(object model)
    {
        var results = new List<ValidationResult>();
        Validator.TryValidateObject(model, new ValidationContext(model), results, validateAllProperties: true);
        return results;
    }

    private static bool HasErrorOn(List<ValidationResult> results, string member) =>
        results.Any(r => r.MemberNames.Contains(member));

    private static CreateLeaveRequest Valid() => new()
    {
        FromDate = new DateOnly(2026, 12, 21),
        ToDate = new DateOnly(2026, 12, 23),
        Reason = "Việc gia đình"
    };

    [Fact]
    public void ValidRequest_HasNoErrors() => Assert.Empty(Validate(Valid()));

    [Fact]
    public void SingleDayRequest_IsValid() =>
        Assert.Empty(Validate(new CreateLeaveRequest
        {
            FromDate = new DateOnly(2026, 12, 21),
            ToDate = new DateOnly(2026, 12, 21),
            Reason = "Khám sức khỏe"
        }));

    [Fact]
    public void EndBeforeStart_IsRejected() =>
        Assert.True(HasErrorOn(Validate(new CreateLeaveRequest
        {
            FromDate = new DateOnly(2026, 12, 23),
            ToDate = new DateOnly(2026, 12, 21),
            Reason = "Việc riêng"
        }), nameof(CreateLeaveRequest.ToDate)));

    [Fact]
    public void RequestSpanningTwoYears_IsRejected() =>
        Assert.True(HasErrorOn(Validate(new CreateLeaveRequest
        {
            FromDate = new DateOnly(2026, 12, 30),
            ToDate = new DateOnly(2027, 1, 2),
            Reason = "Về quê"
        }), nameof(CreateLeaveRequest.ToDate)));

    [Fact]
    public void MissingDates_AreRejected()
    {
        var results = Validate(new CreateLeaveRequest { Reason = "Việc riêng" });
        Assert.True(HasErrorOn(results, nameof(CreateLeaveRequest.FromDate)));
        Assert.True(HasErrorOn(results, nameof(CreateLeaveRequest.ToDate)));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void BlankReason_IsRejected(string reason) =>
        Assert.True(HasErrorOn(Validate(new CreateLeaveRequest
        {
            FromDate = new DateOnly(2026, 12, 21),
            ToDate = new DateOnly(2026, 12, 21),
            Reason = reason
        }), nameof(CreateLeaveRequest.Reason)));

    [Theory]
    [InlineData(500, false)]
    [InlineData(501, true)]
    public void ReasonLength_IsCappedAt500(int length, bool expectError) =>
        Assert.Equal(expectError, HasErrorOn(Validate(new CreateLeaveRequest
        {
            FromDate = new DateOnly(2026, 12, 21),
            ToDate = new DateOnly(2026, 12, 21),
            Reason = new string('a', length)
        }), nameof(CreateLeaveRequest.Reason)));
}

public class AttendanceInputValidationTests
{
    private static List<ValidationResult> Validate(AttendanceInput model)
    {
        var results = new List<ValidationResult>();
        Validator.TryValidateObject(model, new ValidationContext(model), results, validateAllProperties: true);
        return results;
    }

    private static bool HasErrorOn(List<ValidationResult> results, string member) =>
        results.Any(r => r.MemberNames.Contains(member));

    private static AttendanceInput Input(string type = "IN", decimal? lat = 10.7769m, decimal? lng = 106.7009m,
        bool? mock = false, string? qr = null) =>
        new() { CheckType = type, Latitude = lat, Longitude = lng, IsMockLocation = mock, QrCode = qr };

    [Theory]
    [InlineData("IN")]
    [InlineData("OUT")]
    public void ValidCheckTypes_AreAccepted(string type) => Assert.Empty(Validate(Input(type)));

    [Theory]
    [InlineData("")]
    [InlineData("in")]
    [InlineData("INOUT")]
    [InlineData("OUT ")]
    [InlineData("CHECKIN")]
    public void InvalidCheckTypes_AreRejected(string type) =>
        Assert.True(HasErrorOn(Validate(Input(type)), nameof(AttendanceInput.CheckType)));

    [Theory]
    [InlineData("90", true)]
    [InlineData("-90", true)]
    [InlineData("0", true)]
    [InlineData("90.000001", false)]
    [InlineData("-91", false)]
    public void LatitudeRange_IsEnforced(string latitude, bool valid) =>
        Assert.Equal(valid, !HasErrorOn(
            Validate(Input(lat: decimal.Parse(latitude, System.Globalization.CultureInfo.InvariantCulture))),
            nameof(AttendanceInput.Latitude)));

    [Theory]
    [InlineData("180", true)]
    [InlineData("-180", true)]
    [InlineData("180.000001", false)]
    [InlineData("-181", false)]
    public void LongitudeRange_IsEnforced(string longitude, bool valid) =>
        Assert.Equal(valid, !HasErrorOn(
            Validate(Input(lng: decimal.Parse(longitude, System.Globalization.CultureInfo.InvariantCulture))),
            nameof(AttendanceInput.Longitude)));

    [Fact]
    public void MissingCoordinates_AreRejected()
    {
        var results = Validate(Input(lat: null, lng: null));
        Assert.True(HasErrorOn(results, nameof(AttendanceInput.Latitude)));
        Assert.True(HasErrorOn(results, nameof(AttendanceInput.Longitude)));
    }

    [Fact]
    public void MissingMockLocationFlag_IsRejected() =>
        Assert.True(HasErrorOn(Validate(Input(mock: null)), nameof(AttendanceInput.IsMockLocation)));

    [Fact]
    public void QrCodeLongerThan120Characters_IsRejected() =>
        Assert.True(HasErrorOn(Validate(Input(qr: new string('a', 121))), nameof(AttendanceInput.QrCode)));

    [Fact]
    public void Json_WithUnknownMember_IsRejected()
    {
        // Chặn client gửi thêm trường như employeeId/userId: danh tính chỉ lấy từ token.
        const string json = """{"checkType":"IN","latitude":10.7,"longitude":106.7,"isMockLocation":false,"employeeId":5}""";
        Assert.Throws<JsonException>(() =>
            JsonSerializer.Deserialize<AttendanceInput>(json, new JsonSerializerOptions(JsonSerializerDefaults.Web)));
    }

    [Fact]
    public void Json_WithKnownMembers_Deserializes()
    {
        const string json = """{"checkType":"OUT","latitude":10.7,"longitude":106.7,"isMockLocation":false}""";
        var input = JsonSerializer.Deserialize<AttendanceInput>(json, new JsonSerializerOptions(JsonSerializerDefaults.Web));
        Assert.NotNull(input);
        Assert.Equal("OUT", input.CheckType);
        Assert.Empty(Validate(input));
    }
}

public class PasswordRecoveryValidationTests
{
    [Theory]
    [InlineData("employee@example.test", true)]
    [InlineData("not-an-email", false)]
    [InlineData("", false)]
    public void ForgotAcceptsARegisteredEmailWithoutUsername(string email, bool expected)
    {
        var request = new ForgotPasswordInput { Email = email };
        Assert.Equal(expected, Validator.TryValidateObject(
            request, new ValidationContext(request), [], validateAllProperties: true));
    }

    [Theory]
    [InlineData("employee@example.test", null, true)]
    [InlineData(null, "nv01", true)]
    [InlineData(null, null, false)]
    [InlineData("not-an-email", null, false)]
    public void ResetAcceptsAnEmailOrLegacyUsername(string? email, string? username, bool expected)
    {
        var request = new ResetPasswordInput
        {
            Email = email,
            Username = username,
            Code = "012345",
            NewPassword = "NewPassword12!",
            ConfirmPassword = "NewPassword12!"
        };

        Assert.Equal(expected, Validator.TryValidateObject(
            request, new ValidationContext(request), [], validateAllProperties: true));
    }
}
