using System.Security.Cryptography;
using System.Text;

namespace AttendanceApp.Auth;

internal static class PasswordRecoveryToken
{
    public static string Create() => RandomNumberGenerator.GetInt32(1_000_000).ToString("D6");

    public static string Hash(string token) =>
        Convert.ToHexString(SHA256.HashData(Encoding.ASCII.GetBytes(token.ToUpperInvariant())));

    public static bool Verify(string token, string hash) => CryptographicOperations.FixedTimeEquals(
        Encoding.ASCII.GetBytes(Hash(token)), Encoding.ASCII.GetBytes(hash));
}
