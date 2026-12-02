using System;

namespace AdsorixSDK.Internal
{
    /// <summary>
    /// What the public classes need from the platform: the Android SDK, the iOS SDK, or the stub in the editor. A backend may call its
    /// callbacks from any thread; <see cref="RewardedAd"/> moves them to the Unity main thread before the game hears of them.
    /// </summary>
    internal interface IBackend
    {
        /// <summary>Sets up the native SDK. Throws <see cref="AdsorixError"/> (INVALID_CONFIG) when it refuses the configuration.</summary>
        void Initialize(AdsorixConfig config);

        /// <summary>Asks for an ad. <c>handle</c> is whatever the backend needs to show it later.</summary>
        void Load(string zoneKey, string userId, Action<object, Reward> onLoaded, Action<AdsorixError> onFailed);

        /// <summary>Shows a loaded ad. Ends with exactly one of <c>onClosed</c> or <c>onError</c>; <c>onEarned</c> comes before <c>onClosed</c>.</summary>
        void Show(object handle, Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError);
    }

    /// <summary>The platform has no player (a desktop build): every request says so instead of pretending.</summary>
    internal sealed class UnsupportedBackend : IBackend
    {
        private static AdsorixError Unsupported()
        {
            return new AdsorixError(AdsorixErrorCode.NotAvailable, "rewarded ads run on Android and iOS; this platform has no player");
        }

        public void Initialize(AdsorixConfig config)
        {
        }

        public void Load(string zoneKey, string userId, Action<object, Reward> onLoaded, Action<AdsorixError> onFailed)
        {
            onFailed(Unsupported());
        }

        public void Show(object handle, Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
        {
            onError(Unsupported());
        }
    }
}
