using System;
using AdsorixSDK.Internal;
using UnityEngine;

namespace AdsorixSDK
{
    /// <summary>
    /// A rewarded ad: the player chooses to watch it and gets something in return.
    /// <code>
    /// RewardedAd.Load("ZONE_KEY", "player-7", ad =>
    /// {
    ///     ad.Show(reward => ShowCoins(reward.Amount), earned => { }, error => Debug.Log(error));
    /// }, error => Debug.Log(error));
    /// </code>
    /// Every callback runs on the Unity main thread. <c>onEarned</c> tells the game so that the player sees it. If the placement has a
    /// callback address, Adsorix also tells <b>your server</b> with a signed call: that is the one to trust before giving anything of value.
    /// </summary>
    public sealed class RewardedAd
    {
        // One ad on the screen at a time, the same rule as in the Android SDK.
        private static bool onScreen;

        private readonly object handle;
        private readonly long loadedAtMillis;
        private bool shown;

        private RewardedAd(object handle, Reward reward)
        {
            this.handle = handle;
            Reward = reward;
            loadedAtMillis = NowMillis();
        }

        /// <summary>What the player gets for watching, as set for the placement in the Adsorix panel.</summary>
        public Reward Reward { get; private set; }

        /// <summary>An ad can be used for 25 minutes after it was loaded (the links in it are good for 30).</summary>
        public bool IsExpired
        {
            get { return Rules.IsExpired(loadedAtMillis, NowMillis()); }
        }

        /// <summary>
        /// Asks for an ad. <paramref name="userId"/> is who is playing, in your own system: it comes back to your server with the reward, so it
        /// can say who to give it to (letters, digits and <c>_ . : @ -</c>, up to 64 characters). It is required when the placement calls your server.
        /// </summary>
        public static void Load(string zoneKey, string userId, Action<RewardedAd> onLoaded, Action<AdsorixError> onFailed)
        {
            IBackend backend;
            try
            {
                backend = Adsorix.Backend; // throws when Initialize was not called
            }
            catch (AdsorixError e)
            {
                Fail(onFailed, e);
                return;
            }
            if (!Rules.ZoneKeyAllowed(zoneKey) || !Rules.UserIdAllowed(userId))
            {
                Fail(onFailed, new AdsorixError(AdsorixErrorCode.InvalidConfig, "the zone key or the user id has the wrong shape"));
                return;
            }

            try
            {
                backend.Load(
                    zoneKey,
                    userId,
                    delegate(object handle, Reward reward)
                    {
                        AdsorixRuntime.Post(delegate
                        {
                            if (onLoaded != null) onLoaded(new RewardedAd(handle, reward));
                        });
                    },
                    delegate(AdsorixError error) { AdsorixRuntime.Post(delegate { Fail(onFailed, error); }); });
            }
            catch (Exception e)
            {
                // Whatever goes wrong, the game hears about it: a silent failure would leave it waiting for ever.
                Fail(onFailed, new AdsorixError(AdsorixErrorCode.Network, "the request failed: " + e.GetType().Name, e));
            }
        }

        /// <summary>
        /// Opens the player over the game. An ad can be shown once. <paramref name="onEarned"/> comes once, before the player closes the ad;
        /// <paramref name="onClosed"/> says whether the reward was earned and ends the show; <paramref name="onError"/> ends it when
        /// something went wrong (then there is no onClosed).
        /// </summary>
        /// <remarks>
        /// While the player is open the game is paused by the system, so on a phone the callbacks that arrive meanwhile are delivered
        /// in order as soon as the game is running again, that is when the player is closed.
        /// </remarks>
        public void Show(Action<Reward> onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
        {
            if (IsExpired)
            {
                Fail(onError, new AdsorixError(AdsorixErrorCode.Expired, "this ad was loaded too long ago, load a new one"));
                return;
            }
            if (shown || onScreen)
            {
                Fail(onError, new AdsorixError(AdsorixErrorCode.NotAvailable, "this ad was shown already, or another one is on the screen"));
                return;
            }
            shown = true;
            onScreen = true;

            Reward reward = Reward;
            try
            {
                Adsorix.Backend.Show(
                    handle,
                    delegate
                    {
                        AdsorixRuntime.Post(delegate
                        {
                            if (onEarned != null) onEarned(reward);
                        });
                    },
                    delegate(bool earned)
                    {
                        AdsorixRuntime.Post(delegate
                        {
                            onScreen = false;
                            if (onClosed != null) onClosed(earned);
                        });
                    },
                    delegate(AdsorixError error)
                    {
                        AdsorixRuntime.Post(delegate
                        {
                            onScreen = false;
                            Fail(onError, error);
                        });
                    });
            }
            catch (Exception e)
            {
                onScreen = false;
                AdsorixError error = e as AdsorixError
                    ?? new AdsorixError(AdsorixErrorCode.PlayerFailed, "the player could not be opened: " + e.GetType().Name, e);
                Fail(onError, error);
            }
        }

        private static void Fail(Action<AdsorixError> callback, AdsorixError error)
        {
            if (callback != null)
            {
                callback(error);
            }
            else
            {
                Debug.LogWarning("[Adsorix] " + error);
            }
        }

        private static long NowMillis()
        {
            return DateTime.UtcNow.Ticks / TimeSpan.TicksPerMillisecond;
        }
    }
}
