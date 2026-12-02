using AdsorixSDK.Internal;

namespace AdsorixSDK
{
    /// <summary>
    /// Entry point. Call <see cref="Initialize"/> once on the Unity main thread, for example in a script's <c>Awake</c> of the first scene,
    /// then load and show ads with <see cref="RewardedAd"/>.
    /// <code>
    /// Adsorix.Initialize(new AdsorixConfig());
    /// RewardedAd.Load("YOUR_ZONE_KEY", "player-7", ad => ad.Show(reward => Give(reward), earned => { }, error => { }), error => { });
    /// </code>
    /// </summary>
    public static class Adsorix
    {
        public const string Version = "0.2.0";

        private static IBackend backend;

        /// <summary>
        /// Sets up the SDK. The address must be https (or http with <see cref="AdsorixConfig.AllowInsecure"/>). Throws an
        /// <see cref="AdsorixError"/> with the code INVALID_CONFIG when it is not. In the Unity editor the stub is used (see <see cref="AdsorixStub"/>).
        /// </summary>
        public static void Initialize(AdsorixConfig config)
        {
            if (config == null) config = new AdsorixConfig();
            if (!Rules.BaseUrlAllowed(config.BaseUrl, config.AllowInsecure))
            {
                throw new AdsorixError(AdsorixErrorCode.InvalidConfig, "baseUrl must be an https address");
            }

            AdsorixRuntime.Ensure();
            IBackend chosen = backend ?? Backends.Create();
            AdsorixConfig copy = Copy(config);
            chosen.Initialize(copy);
            backend = chosen;
        }

        /// <summary>The same, with the defaults (the Adsorix ad server, device checks on, no consent given).</summary>
        public static void Initialize()
        {
            Initialize(new AdsorixConfig());
        }

        internal static IBackend Backend
        {
            get
            {
                if (backend == null) throw new AdsorixError(AdsorixErrorCode.InvalidConfig, "Adsorix.Initialize was not called");
                return backend;
            }
        }

        // The game may change its own object later; what the SDK was started with must not change underneath it.
        private static AdsorixConfig Copy(AdsorixConfig config)
        {
            Consent consent = config.Consent ?? new Consent();
            return new AdsorixConfig
            {
                BaseUrl = Rules.NormalizeBaseUrl(config.BaseUrl),
                AllowInsecure = config.AllowInsecure,
                DeviceChecks = config.DeviceChecks,
                AdvertisingId = config.AdvertisingId,
                Consent = new Consent
                {
                    GdprApplies = consent.GdprApplies,
                    TcString = consent.TcString,
                    ChildDirected = consent.ChildDirected,
                    Advertising = consent.Advertising,
                },
            };
        }
    }
}
