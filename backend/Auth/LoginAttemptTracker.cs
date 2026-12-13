using Microsoft.Extensions.Caching.Memory;

namespace AttendanceApp.Auth;

public sealed class LoginAttemptTracker(TimeProvider timeProvider) : IDisposable
{
    private static readonly TimeSpan FailureWindow = TimeSpan.FromMinutes(15);

    private readonly MemoryCache attempts = new(new MemoryCacheOptions { SizeLimit = 10_000 });
    private readonly object gate = new();

    public TimeSpan? RetryAfter(string key)
    {
        lock (gate)
        {
            return RemainingLock(attempts.Get<Attempt>(key), timeProvider.GetUtcNow());
        }
    }

    public TimeSpan? RecordResult(string key, bool verified)
    {
        lock (gate)
        {
            var now = timeProvider.GetUtcNow();
            var previous = attempts.Get<Attempt>(key);
            if (RemainingLock(previous, now) is { } retryAfter)
                return retryAfter;

            if (verified)
            {
                attempts.Remove(key);
                return null;
            }

            var failures = previous is { Failures: < 5, ExpiresAt: var expiresAt } && expiresAt > now
                ? previous.Failures + 1
                : 1;
            var delay = failures switch
            {
                3 => TimeSpan.FromSeconds(30),
                5 => TimeSpan.FromSeconds(60),
                _ => TimeSpan.Zero
            };
            attempts.Set(key, new Attempt(failures, now + delay, now + FailureWindow),
                new MemoryCacheEntryOptions { Size = 1, AbsoluteExpirationRelativeToNow = FailureWindow });
            return delay > TimeSpan.Zero ? delay : null;
        }
    }

    private static TimeSpan? RemainingLock(Attempt? attempt, DateTimeOffset now) =>
        attempt is { LockedUntil: var unlockAt } && unlockAt > now ? unlockAt - now : null;

    public void Dispose() => attempts.Dispose();

    private sealed record Attempt(int Failures, DateTimeOffset LockedUntil, DateTimeOffset ExpiresAt);
}
