using System;
using UnityEngine;

namespace AdsorixSDK
{
    /// <summary>
    /// Settings of the stub that stands in for the real player in the Unity editor, so that a game can be tested there. The stub never
    /// contacts the ad server and never plays an ad: it waits and answers with a fake reward, and says so in the console.
    /// </summary>
    public static class AdsorixStub
    {
        /// <summary>How long a fake load takes, in seconds.</summary>
        public static float LoadDelaySeconds = 0.5f;

        /// <summary>How long the fake ad "plays" before the reward arrives, in seconds.</summary>
        public static float WatchSeconds = 2f;

        /// <summary>What the fake ad gives.</summary>
        public static Reward Reward = new Reward("Stub coins", 10);

        /// <summary>Set this to make the next load fail with that code, to test how the game handles it. It is cleared by the load.</summary>
        public static AdsorixErrorCode? FailNextLoadWith;

        /// <summary>When true the fake player is closed before the reward, as if the player left early.</summary>
        public static bool CloseEarly;
    }
}

namespace AdsorixSDK.Internal
{
    /// <summary>The backend in the editor: no native code exists there, so the answers are made up (and logged as such).</summary>
    internal sealed class StubBackend : IBackend
    {
        private const string Tag = "[Adsorix STUB] ";

        public void Initialize(AdsorixConfig config)
        {
            Debug.LogWarning(Tag + "running in the editor: no ad is loaded from " + config.BaseUrl + " and no real ad is shown. "
                + "Rewards are made up. Test on a device for the real thing.");
        }

        public void Load(string zoneKey, string userId, Action<object, Reward> onLoaded, Action<AdsorixError> onFailed)
        {
            Debug.Log(Tag + "load zone " + zoneKey + " (fake, " + AdsorixStub.LoadDelaySeconds + "s)");
            AdsorixErrorCode? fail = AdsorixStub.FailNextLoadWith;
            AdsorixStub.FailNextLoadWith = null;
            AdsorixRuntime.After(AdsorixStub.LoadDelaySeconds, delegate
            {
                if (fail.HasValue)
                {
                    onFailed(new AdsorixError(fail.Value, "stub: failure requested with AdsorixStub.FailNextLoadWith"));
                    return;
                }
                onLoaded(new object(), AdsorixStub.Reward);
            });
        }

        public void Show(object handle, Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
        {
            Debug.LogWarning(Tag + "showing a fake ad for " + AdsorixStub.WatchSeconds + "s. This is not a real ad and no server is told.");
            if (AdsorixStub.CloseEarly)
            {
                AdsorixRuntime.After(AdsorixStub.WatchSeconds, delegate
                {
                    Debug.Log(Tag + "closed early, no reward");
                    onClosed(false);
                });
                return;
            }
            AdsorixRuntime.After(AdsorixStub.WatchSeconds, delegate
            {
                Debug.Log(Tag + "fake reward earned");
                onEarned();
                AdsorixRuntime.After(0.5f, delegate
                {
                    Debug.Log(Tag + "closed");
                    onClosed(true);
                });
            });
        }
    }
}
