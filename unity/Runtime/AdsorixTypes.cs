// Platform-neutral types: no UnityEngine here, so they compile and are tested outside Unity too. Kept to C# 5 syntax for the same reason.
using System;

namespace AdsorixSDK
{
    /// <summary>Why something did not work. The same six codes as the Android, iOS, Flutter and React Native SDKs.</summary>
    public enum AdsorixErrorCode
    {
        /// <summary>The SDK was not initialised, or the zone, the user id or the address is wrong.</summary>
        InvalidConfig,

        /// <summary>There is no ad for this visitor right now (or a limit was reached). Try again later.</summary>
        NoFill,

        /// <summary>The ad server could not be reached or answered something unexpected.</summary>
        Network,

        /// <summary>The ad was loaded too long ago; load a new one.</summary>
        Expired,

        /// <summary>The ad was shown already, another ad is on the screen, or this platform cannot show ads.</summary>
        NotAvailable,

        /// <summary>The player could not be opened or failed to load.</summary>
        PlayerFailed,
    }

    /// <summary>Why something did not work. <see cref="Exception.Message"/> is for developers (logs), not for players.</summary>
    public sealed class AdsorixError : Exception
    {
        private readonly AdsorixErrorCode code;

        public AdsorixError(AdsorixErrorCode code, string message)
            : base(message)
        {
            this.code = code;
        }

        public AdsorixError(AdsorixErrorCode code, string message, Exception inner)
            : base(message, inner)
        {
            this.code = code;
        }

        public AdsorixErrorCode Code
        {
            get { return code; }
        }

        /// <summary>The code as written in the other SDKs and in the documentation, for example "NO_FILL".</summary>
        public string CodeName
        {
            get { return NameOf(code); }
        }

        public override string ToString()
        {
            return "AdsorixError(" + CodeName + ": " + Message + ")";
        }

        /// <summary>The code written the same way on every platform (INVALID_CONFIG, NO_FILL, NETWORK, EXPIRED, NOT_AVAILABLE, PLAYER_FAILED).</summary>
        public static string NameOf(AdsorixErrorCode code)
        {
            switch (code)
            {
                case AdsorixErrorCode.InvalidConfig: return "INVALID_CONFIG";
                case AdsorixErrorCode.NoFill: return "NO_FILL";
                case AdsorixErrorCode.Network: return "NETWORK";
                case AdsorixErrorCode.Expired: return "EXPIRED";
                case AdsorixErrorCode.NotAvailable: return "NOT_AVAILABLE";
                default: return "PLAYER_FAILED";
            }
        }

        /// <summary>Reads a code name sent by a native SDK. Anything unknown is a network-style failure, never a crash.</summary>
        public static AdsorixErrorCode ParseCode(string name)
        {
            switch ((name ?? string.Empty).ToUpperInvariant())
            {
                case "INVALID_CONFIG": return AdsorixErrorCode.InvalidConfig;
                case "NO_FILL": return AdsorixErrorCode.NoFill;
                case "EXPIRED": return AdsorixErrorCode.Expired;
                case "NOT_AVAILABLE": return AdsorixErrorCode.NotAvailable;
                case "PLAYER_FAILED": return AdsorixErrorCode.PlayerFailed;
                default: return AdsorixErrorCode.Network;
            }
        }
    }

    /// <summary>What a rewarded ad gives, as set for the placement in the Adsorix panel.</summary>
    public sealed class Reward
    {
        private readonly string name;
        private readonly int amount;

        public Reward(string name, int amount)
        {
            this.name = name;
            this.amount = amount;
        }

        public string Name
        {
            get { return name; }
        }

        public int Amount
        {
            get { return amount; }
        }

        public override string ToString()
        {
            return "Reward(" + name + " x" + amount + ")";
        }
    }

    /// <summary>
    /// The player's choices. <see cref="GdprApplies"/> and <see cref="TcString"/> are the IAB TCF values when the game has a consent
    /// platform; <see cref="ChildDirected"/> must be true for a game aimed at children (nothing that recognises the player is used then).
    /// </summary>
    public sealed class Consent
    {
        public Consent()
        {
        }

        public bool? GdprApplies { get; set; }

        public string TcString { get; set; }

        public bool ChildDirected { get; set; }

        /// <summary>The player agreed to be recognised for advertising. This is what allows the advertising ID to be sent.</summary>
        public bool Advertising { get; set; }
    }

    /// <summary>What the game tells the SDK once, when it starts (see <see cref="Adsorix.Initialize"/>).</summary>
    public sealed class AdsorixConfig
    {
        public AdsorixConfig()
        {
            BaseUrl = "https://ads.adsorix.com";
            DeviceChecks = true;
            Consent = new Consent();
        }

        /// <summary>Address of the Adsorix ad server. Must be https; plain http is only accepted with <see cref="AllowInsecure"/> (development).</summary>
        public string BaseUrl { get; set; }

        /// <summary>Accept an http <see cref="BaseUrl"/>. Never switch this on in a released game.</summary>
        public bool AllowInsecure { get; set; }

        /// <summary>
        /// Tell the server whether this looks like an emulator, a rooted phone or a side-loaded app when a reward is claimed. The server does
        /// not give rewards for such claims. Switch off only for tests on an emulator.
        /// </summary>
        public bool DeviceChecks { get; set; }

        /// <summary>What the player agreed to. Without <see cref="Consent.Advertising"/> no advertising identifier is ever sent.</summary>
        public Consent Consent { get; set; }

        /// <summary>The advertising ID (GAID or IDFA), if the game has it. It is only sent with <see cref="Consent.Advertising"/>; the SDK never reads it itself.</summary>
        public string AdvertisingId { get; set; }
    }
}
