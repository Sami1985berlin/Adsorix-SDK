// The rules every platform shares, apart from Unity so that they can be tested on the development machine (C# 5 syntax on purpose).
using System;
using System.Text.RegularExpressions;

namespace AdsorixSDK
{
    internal static class Rules
    {
        /// <summary>An ad can be used for 25 minutes after it was loaded (the links in it are good for 30).</summary>
        public const long ExpiresAfterMillis = 25L * 60L * 1000L;

        // \A and \z, not ^ and $: in .NET "$" also matches before a final line break, which would let "abc\n" through.
        private static readonly Regex ZoneKey = new Regex(@"\A[0-9A-Za-z]{16}\z", RegexOptions.CultureInvariant);
        private static readonly Regex UserId = new Regex(@"\A[A-Za-z0-9_.:@\-]{1,64}\z", RegexOptions.CultureInvariant);
        private static readonly Regex AdvertisingIdFormat = new Regex(@"\A[A-Za-z0-9_\-]{8,64}\z", RegexOptions.CultureInvariant);
        private static readonly Regex Host = new Regex(@"\Ahttps?://([^/:?#@]+)(:\d{1,5})?(/.*)?\z", RegexOptions.CultureInvariant);

        public static bool ZoneKeyAllowed(string zoneKey)
        {
            return zoneKey != null && ZoneKey.IsMatch(zoneKey);
        }

        /// <summary>The user id is optional; when given, letters, digits and _ . : @ - up to 64 characters.</summary>
        public static bool UserIdAllowed(string userId)
        {
            return userId == null || UserId.IsMatch(userId);
        }

        public static bool BaseUrlAllowed(string url, bool allowInsecure)
        {
            if (url == null) return false;
            string lower = url.Trim().ToLowerInvariant();
            if (lower.StartsWith("https://", StringComparison.Ordinal)) return HostOf(lower) != null;
            return allowInsecure && lower.StartsWith("http://", StringComparison.Ordinal) && HostOf(lower) != null;
        }

        public static string NormalizeBaseUrl(string url)
        {
            return url.Trim().TrimEnd('/');
        }

        private static string HostOf(string url)
        {
            Match m = Host.Match(url);
            if (!m.Success) return null;
            string host = m.Groups[1].Value;
            return host.Trim().Length == 0 ? null : host;
        }

        public static bool IsExpired(long loadedAtMillis, long nowMillis)
        {
            return nowMillis - loadedAtMillis > ExpiresAfterMillis;
        }

        /// <summary>
        /// The advertising ID identifies a person across apps: it only goes out when the player agreed, and never for a child. The native SDKs
        /// apply the same rule again; this is the first line.
        /// </summary>
        public static string AdvertisingIdToSend(AdsorixConfig config)
        {
            string id = config.AdvertisingId;
            Consent consent = config.Consent ?? new Consent();
            if (id == null || !consent.Advertising || consent.ChildDirected) return null;
            return AdvertisingIdFormat.IsMatch(id) ? id : null;
        }
    }
}
