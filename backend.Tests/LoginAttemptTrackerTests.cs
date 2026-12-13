using AttendanceApp.Auth;
using Xunit;

namespace backend.Tests;

public class LoginAttemptTrackerTests
{
    private sealed class FakeClock(DateTimeOffset start) : TimeProvider
    {
        private DateTimeOffset now = start;
        public override DateTimeOffset GetUtcNow() => now;
        public void Advance(TimeSpan by) => now += by;
    }

    private static (LoginAttemptTracker Tracker, FakeClock Clock) Create()
    {
        var clock = new FakeClock(new DateTimeOffset(2026, 12, 13, 8, 0, 0, TimeSpan.Zero));
        return (new LoginAttemptTracker(clock), clock);
    }

    private static void Fail(LoginAttemptTracker tracker, string key, int times)
    {
        for (var i = 0; i < times; i++) Assert.Null(tracker.RecordResult(key, verified: false));
    }

    [Fact]
    public void UnknownAccount_IsNotLocked()
    {
        var (tracker, _) = Create();
        using (tracker) Assert.Null(tracker.RetryAfter("nobody"));
    }

    [Fact]
    public void FirstTwoFailures_DoNotLock()
    {
        var (tracker, _) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            Assert.Null(tracker.RetryAfter("lam"));
        }
    }

    [Fact]
    public void ThirdFailure_LocksFor30Seconds()
    {
        var (tracker, _) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            Assert.Equal(TimeSpan.FromSeconds(30), tracker.RecordResult("lam", verified: false));
            Assert.Equal(TimeSpan.FromSeconds(30), tracker.RetryAfter("lam"));
        }
    }

    [Fact]
    public void RetryAfter_ShrinksAsTimePasses()
    {
        var (tracker, clock) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            clock.Advance(TimeSpan.FromSeconds(10));
            Assert.Equal(TimeSpan.FromSeconds(20), tracker.RetryAfter("lam"));
            clock.Advance(TimeSpan.FromSeconds(20));
            Assert.Null(tracker.RetryAfter("lam"));
        }
    }

    [Fact]
    public void CorrectPasswordDuringLock_IsStillRefused()
    {
        var (tracker, _) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            Assert.Equal(TimeSpan.FromSeconds(30), tracker.RecordResult("lam", verified: true));
        }
    }

    [Fact]
    public void AttemptsDuringLock_DoNotIncreaseTheCounter()
    {
        var (tracker, clock) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            tracker.RecordResult("lam", verified: false);
            tracker.RecordResult("lam", verified: false);
            clock.Advance(TimeSpan.FromSeconds(31));

            // Bộ đếm vẫn ở 3: lần sai thứ 4 chưa khóa, lần thứ 5 khóa 60 giây.
            Assert.Null(tracker.RecordResult("lam", verified: false));
            Assert.Equal(TimeSpan.FromSeconds(60), tracker.RecordResult("lam", verified: false));
        }
    }

    [Fact]
    public void FifthFailure_LocksFor60Seconds()
    {
        var (tracker, clock) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            clock.Advance(TimeSpan.FromSeconds(31));
            Fail(tracker, "lam", 1);
            Assert.Equal(TimeSpan.FromSeconds(60), tracker.RecordResult("lam", verified: false));
        }
    }

    [Fact]
    public void AfterTheSixtySecondLock_TheCycleStartsOver()
    {
        var (tracker, clock) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            clock.Advance(TimeSpan.FromSeconds(31));
            Fail(tracker, "lam", 1);
            tracker.RecordResult("lam", verified: false);
            clock.Advance(TimeSpan.FromSeconds(61));

            Fail(tracker, "lam", 2);
            Assert.Equal(TimeSpan.FromSeconds(30), tracker.RecordResult("lam", verified: false));
        }
    }

    [Fact]
    public void SuccessfulLogin_ResetsTheCounter()
    {
        var (tracker, _) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            Assert.Null(tracker.RecordResult("lam", verified: true));
            Fail(tracker, "lam", 2);
            Assert.Null(tracker.RetryAfter("lam"));
        }
    }

    [Fact]
    public void FailuresOlderThan15Minutes_AreForgotten()
    {
        var (tracker, clock) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            clock.Advance(TimeSpan.FromMinutes(16));

            // Nếu bộ đếm không hết hạn, lần sai này đã là lần thứ 3 và bị khóa.
            Fail(tracker, "lam", 2);
            Assert.Equal(TimeSpan.FromSeconds(30), tracker.RecordResult("lam", verified: false));
        }
    }

    [Fact]
    public void DifferentAccounts_AreTrackedIndependently()
    {
        var (tracker, _) = Create();
        using (tracker)
        {
            Fail(tracker, "lam", 2);
            tracker.RecordResult("lam", verified: false);
            Assert.NotNull(tracker.RetryAfter("lam"));
            Assert.Null(tracker.RetryAfter("an"));
            Assert.Null(tracker.RecordResult("an", verified: false));
        }
    }
}
