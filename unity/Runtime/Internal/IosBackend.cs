#if UNITY_IOS && !UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using UnityEngine;

namespace AdsorixSDK.Internal
{
    /// <summary>
    /// Talks to the Swift SDK through Plugins/iOS/AdsorixUnityBridge.mm (plain C functions, called with DllImport). Answers do not come back
    /// as return values: the bridge sends them with UnitySendMessage to the hidden object of <see cref="AdsorixRuntime"/> as small JSON
    /// texts, which <see cref="Dispatch"/> hands to the request they belong to. The request id is made here and travels both ways.
    /// </summary>
    internal sealed class IosBackend : IBackend
    {
        [DllImport("__Internal")]
        private static extern int adsorix_unity_initialize(string configJson);

        [DllImport("__Internal")]
        private static extern void adsorix_unity_load(string id, string zoneKey, string userId);

        [DllImport("__Internal")]
        private static extern void adsorix_unity_show(string id);

        [Serializable]
        private class ConfigMessage
        {
            public string baseUrl;
            public bool allowInsecure;
            public bool deviceChecks;
            public int gdpr; // -1 not known, 0 does not apply, 1 applies
            public string tcString; // empty means none
            public bool childDirected;
            public bool advertising;
            public string advertisingId; // empty means none
        }

        [Serializable]
        private class NativeEvent
        {
            public string kind; // loaded, failed, reward, closed, error
            public string id;
            public string name;
            public int amount;
            public string code;
            public string message;
            public bool earned;
        }

        private sealed class LoadRequest
        {
            public Action<object, Reward> OnLoaded;
            public Action<AdsorixError> OnFailed;
        }

        private sealed class ShowRequest
        {
            public Action OnEarned;
            public Action<bool> OnClosed;
            public Action<AdsorixError> OnError;
        }

        // Only touched on the Unity main thread (UnitySendMessage and the game's own calls both run there).
        private static readonly Dictionary<string, LoadRequest> loads = new Dictionary<string, LoadRequest>();
        private static readonly Dictionary<string, ShowRequest> shows = new Dictionary<string, ShowRequest>();

        public void Initialize(AdsorixConfig config)
        {
            Consent consent = config.Consent ?? new Consent();
            var message = new ConfigMessage
            {
                baseUrl = Rules.NormalizeBaseUrl(config.BaseUrl),
                allowInsecure = config.AllowInsecure,
                deviceChecks = config.DeviceChecks,
                gdpr = consent.GdprApplies.HasValue ? (consent.GdprApplies.Value ? 1 : 0) : -1,
                tcString = consent.TcString ?? string.Empty,
                childDirected = consent.ChildDirected,
                advertising = consent.Advertising,
                advertisingId = Rules.AdvertisingIdToSend(config) ?? string.Empty,
            };
            if (adsorix_unity_initialize(JsonUtility.ToJson(message)) == 0)
            {
                throw new AdsorixError(AdsorixErrorCode.InvalidConfig, "the iOS SDK refused the configuration (baseUrl must be an https address)");
            }
        }

        public void Load(string zoneKey, string userId, Action<object, Reward> onLoaded, Action<AdsorixError> onFailed)
        {
            string id = Guid.NewGuid().ToString("N");
            loads[id] = new LoadRequest { OnLoaded = onLoaded, OnFailed = onFailed };
            adsorix_unity_load(id, zoneKey, userId);
        }

        public void Show(object handle, Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
        {
            var id = handle as string;
            if (id == null)
            {
                onError(new AdsorixError(AdsorixErrorCode.NotAvailable, "this ad does not belong to the iOS SDK"));
                return;
            }
            shows[id] = new ShowRequest { OnEarned = onEarned, OnClosed = onClosed, OnError = onError };
            adsorix_unity_show(id);
        }

        /// <summary>Takes one message of the bridge. A message nobody waits for any more is ignored.</summary>
        internal static void Dispatch(string json)
        {
            NativeEvent e;
            try
            {
                e = JsonUtility.FromJson<NativeEvent>(json);
            }
            catch (ArgumentException)
            {
                Debug.LogError("[Adsorix] unreadable message from the iOS bridge: " + json);
                return;
            }
            if (e == null || string.IsNullOrEmpty(e.id)) return;

            LoadRequest load;
            ShowRequest show;
            switch (e.kind)
            {
                case "loaded":
                    if (loads.TryGetValue(e.id, out load))
                    {
                        loads.Remove(e.id);
                        load.OnLoaded(e.id, new Reward(e.name, e.amount));
                    }
                    break;
                case "failed":
                    if (loads.TryGetValue(e.id, out load))
                    {
                        loads.Remove(e.id);
                        load.OnFailed(ErrorOf(e));
                    }
                    break;
                case "reward":
                    if (shows.TryGetValue(e.id, out show)) show.OnEarned();
                    break;
                case "closed":
                    if (shows.TryGetValue(e.id, out show))
                    {
                        shows.Remove(e.id);
                        show.OnClosed(e.earned);
                    }
                    break;
                case "error":
                    if (shows.TryGetValue(e.id, out show))
                    {
                        shows.Remove(e.id);
                        show.OnError(ErrorOf(e));
                    }
                    break;
            }
        }

        private static AdsorixError ErrorOf(NativeEvent e)
        {
            return new AdsorixError(AdsorixError.ParseCode(e.code), string.IsNullOrEmpty(e.message) ? "no message" : e.message);
        }
    }
}
#endif
