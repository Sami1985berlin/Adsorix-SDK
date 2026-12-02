#if UNITY_ANDROID && !UNITY_EDITOR
using System;
using System.Collections.Generic;
using UnityEngine;

namespace AdsorixSDK.Internal
{
    /// <summary>
    /// Talks to the Kotlin SDK (com.adsorix.sdk.*, shipped as an .aar). The Kotlin API has nullable arguments (the consent flag, the TCF
    /// string, the user id) that AndroidJavaObject cannot pass reliably: a null has no type, so the method lookup guesses. The calls here
    /// therefore name the exact JNI signature and pass the arguments as jvalue, with the @JvmStatic entry points of the SDK
    /// (Adsorix.initialize, RewardedAd.load) and the plain member RewardedAd.show. Lambdas and the Kotlin companion are not used at all:
    /// the callbacks are the Java-visible interfaces RewardedAd.LoadCallback and RewardedAd.ShowCallback, implemented with AndroidJavaProxy.
    /// </summary>
    internal sealed class AndroidBackend : IBackend
    {
        private const string MissingLibrary =
            "the Adsorix Android library is not in the build: put adsorix-sdk.aar into Runtime/Plugins/Android (see the README.txt there)";

        public void Initialize(AdsorixConfig config)
        {
            Consent consent = config.Consent ?? new Consent();
            var refs = new List<IntPtr>();
            AndroidJavaObject gdpr = null;
            try
            {
                using (AndroidJavaObject activity = CurrentActivity())
                {
                    if (consent.GdprApplies.HasValue) gdpr = BoxBoolean(consent.GdprApplies.Value);

                    var consentArgs = new jvalue[4];
                    consentArgs[0].l = gdpr != null ? gdpr.GetRawObject() : IntPtr.Zero;
                    consentArgs[1].l = NewString(consent.TcString, refs);
                    consentArgs[2].z = consent.ChildDirected;
                    consentArgs[3].z = consent.Advertising;
                    IntPtr consentClass = FindClass("com/adsorix/sdk/Consent", refs);
                    IntPtr consentCtor = Method(consentClass, "<init>", "(Ljava/lang/Boolean;Ljava/lang/String;ZZ)V", false);
                    IntPtr consentObject = AndroidJNI.NewObject(consentClass, consentCtor, consentArgs);
                    Track(consentObject, refs);
                    ThrowIfPending(AdsorixErrorCode.InvalidConfig);

                    var configArgs = new jvalue[5];
                    configArgs[0].l = NewString(Rules.NormalizeBaseUrl(config.BaseUrl), refs);
                    configArgs[1].z = config.AllowInsecure;
                    configArgs[2].z = config.DeviceChecks;
                    configArgs[3].l = consentObject;
                    configArgs[4].l = NewString(Rules.AdvertisingIdToSend(config), refs);
                    IntPtr configClass = FindClass("com/adsorix/sdk/AdsorixConfig", refs);
                    IntPtr configCtor = Method(configClass, "<init>",
                        "(Ljava/lang/String;ZZLcom/adsorix/sdk/Consent;Ljava/lang/String;)V", false);
                    IntPtr configObject = AndroidJNI.NewObject(configClass, configCtor, configArgs);
                    Track(configObject, refs);
                    ThrowIfPending(AdsorixErrorCode.InvalidConfig);

                    var initArgs = new jvalue[2];
                    initArgs[0].l = activity.GetRawObject();
                    initArgs[1].l = configObject;
                    IntPtr sdkClass = FindClass("com/adsorix/sdk/Adsorix", refs);
                    IntPtr init = Method(sdkClass, "initialize", "(Landroid/content/Context;Lcom/adsorix/sdk/AdsorixConfig;)V", true);
                    AndroidJNI.CallStaticVoidMethod(sdkClass, init, initArgs);
                    ThrowIfPending(AdsorixErrorCode.InvalidConfig);
                }
            }
            catch (AdsorixError)
            {
                throw;
            }
            catch (Exception e)
            {
                throw new AdsorixError(AdsorixErrorCode.InvalidConfig, "the Android SDK could not be set up: " + e.Message, e);
            }
            finally
            {
                if (gdpr != null) gdpr.Dispose();
                Release(refs);
            }
        }

        public void Load(string zoneKey, string userId, Action<object, Reward> onLoaded, Action<AdsorixError> onFailed)
        {
            var callback = new LoadProxy(onLoaded, onFailed);
            var callbackArgs = new object[] { callback };
            jvalue[] proxyRef = null;
            var refs = new List<IntPtr>();
            try
            {
                using (AndroidJavaObject activity = CurrentActivity())
                {
                    proxyRef = AndroidJNIHelper.CreateJNIArgArray(callbackArgs);
                    var args = new jvalue[4];
                    args[0].l = activity.GetRawObject();
                    args[1].l = NewString(zoneKey, refs);
                    args[2].l = NewString(userId, refs); // null stays a real Java null here
                    args[3].l = proxyRef[0].l;
                    IntPtr cls = FindClass("com/adsorix/sdk/RewardedAd", refs);
                    IntPtr load = Method(cls, "load",
                        "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Lcom/adsorix/sdk/RewardedAd$LoadCallback;)V", true);
                    AndroidJNI.CallStaticVoidMethod(cls, load, args);
                    ThrowIfPending(AdsorixErrorCode.Network);
                }
            }
            catch (AdsorixError e)
            {
                onFailed(e);
            }
            catch (Exception e)
            {
                onFailed(new AdsorixError(AdsorixErrorCode.Network, "the request could not be started: " + e.Message, e));
            }
            finally
            {
                if (proxyRef != null) AndroidJNIHelper.DeleteJNIArgArray(callbackArgs, proxyRef);
                Release(refs);
            }
        }

        public void Show(object handle, Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
        {
            var ad = handle as AndroidJavaObject;
            if (ad == null)
            {
                onError(new AdsorixError(AdsorixErrorCode.NotAvailable, "this ad does not belong to the Android SDK"));
                return;
            }
            var callback = new ShowProxy(onEarned, onClosed, onError);
            var callbackArgs = new object[] { callback };
            jvalue[] proxyRef = null;
            var refs = new List<IntPtr>();
            try
            {
                using (AndroidJavaObject activity = CurrentActivity())
                {
                    proxyRef = AndroidJNIHelper.CreateJNIArgArray(callbackArgs);
                    var args = new jvalue[2];
                    args[0].l = activity.GetRawObject();
                    args[1].l = proxyRef[0].l;
                    IntPtr cls = FindClass("com/adsorix/sdk/RewardedAd", refs);
                    IntPtr show = Method(cls, "show", "(Landroid/app/Activity;Lcom/adsorix/sdk/RewardedAd$ShowCallback;)V", false);
                    AndroidJNI.CallVoidMethod(ad.GetRawObject(), show, args);
                    ThrowIfPending(AdsorixErrorCode.PlayerFailed);
                }
            }
            catch (AdsorixError e)
            {
                onError(e);
            }
            catch (Exception e)
            {
                onError(new AdsorixError(AdsorixErrorCode.PlayerFailed, "the player could not be opened: " + e.Message, e));
            }
            finally
            {
                if (proxyRef != null) AndroidJNIHelper.DeleteJNIArgArray(callbackArgs, proxyRef);
                Release(refs);
            }
        }

        // --- JNI helpers -----------------------------------------------------------------------------------------------------

        private static AndroidJavaObject CurrentActivity()
        {
            using (var player = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
            {
                AndroidJavaObject activity = player.GetStatic<AndroidJavaObject>("currentActivity");
                if (activity == null) throw new AdsorixError(AdsorixErrorCode.PlayerFailed, "there is no Android activity to show the ad over");
                return activity;
            }
        }

        private static AndroidJavaObject BoxBoolean(bool value)
        {
            using (var type = new AndroidJavaClass("java.lang.Boolean"))
            {
                return type.CallStatic<AndroidJavaObject>("valueOf", value);
            }
        }

        private static IntPtr FindClass(string name, List<IntPtr> refs)
        {
            IntPtr cls = AndroidJNI.FindClass(name);
            if (cls == IntPtr.Zero)
            {
                AndroidJNI.ExceptionClear();
                throw new AdsorixError(AdsorixErrorCode.InvalidConfig, MissingLibrary);
            }
            return Track(cls, refs);
        }

        private static IntPtr Method(IntPtr cls, string name, string signature, bool isStatic)
        {
            IntPtr id = isStatic ? AndroidJNI.GetStaticMethodID(cls, name, signature) : AndroidJNI.GetMethodID(cls, name, signature);
            if (id == IntPtr.Zero)
            {
                AndroidJNI.ExceptionClear();
                throw new AdsorixError(AdsorixErrorCode.InvalidConfig,
                    "the Adsorix Android library does not match this package (" + name + " " + signature + " not found); rebuild the .aar from the same version");
            }
            return id;
        }

        private static IntPtr NewString(string value, List<IntPtr> refs)
        {
            return value == null ? IntPtr.Zero : Track(AndroidJNI.NewStringUTF(value), refs);
        }

        private static IntPtr Track(IntPtr local, List<IntPtr> refs)
        {
            if (local != IntPtr.Zero) refs.Add(local);
            return local;
        }

        private static void Release(List<IntPtr> refs)
        {
            foreach (IntPtr r in refs) AndroidJNI.DeleteLocalRef(r);
            refs.Clear();
        }

        /// <summary>Raw JNI calls do not throw on a Java exception; they leave it pending. Turn it into an <see cref="AdsorixError"/>.</summary>
        private static void ThrowIfPending(AdsorixErrorCode code)
        {
            IntPtr pending = AndroidJNI.ExceptionOccurred();
            if (pending == IntPtr.Zero) return;
            AndroidJNI.ExceptionClear();
            AndroidJNI.DeleteLocalRef(pending);
            throw new AdsorixError(code, "the Android SDK refused the call");
        }

        private static AdsorixError ReadError(object arg)
        {
            var error = arg as AndroidJavaObject;
            if (error == null) return new AdsorixError(AdsorixErrorCode.Network, "unknown error");
            using (AndroidJavaObject code = error.Call<AndroidJavaObject>("getCode"))
            {
                string name = code != null ? code.Call<string>("name") : null;
                return new AdsorixError(AdsorixError.ParseCode(name), error.Call<string>("getMessage") ?? "no message");
            }
        }

        // --- callbacks (called by the Kotlin SDK on the Android main thread, not on the Unity thread) -------------------------

        private sealed class LoadProxy : AndroidJavaProxy
        {
            private readonly Action<object, Reward> onLoaded;
            private readonly Action<AdsorixError> onFailed;

            public LoadProxy(Action<object, Reward> onLoaded, Action<AdsorixError> onFailed)
                : base("com.adsorix.sdk.RewardedAd$LoadCallback")
            {
                this.onLoaded = onLoaded;
                this.onFailed = onFailed;
            }

            public override AndroidJavaObject Invoke(string methodName, object[] args)
            {
                switch (methodName)
                {
                    case "onLoaded":
                        var ad = (AndroidJavaObject)args[0];
                        using (AndroidJavaObject reward = ad.Call<AndroidJavaObject>("getReward"))
                        {
                            onLoaded(ad, new Reward(reward.Call<string>("getName"), reward.Call<int>("getAmount")));
                        }
                        return null;
                    case "onFailed":
                        onFailed(ReadError(args[0]));
                        return null;
                    default:
                        return base.Invoke(methodName, args);
                }
            }
        }

        private sealed class ShowProxy : AndroidJavaProxy
        {
            private readonly Action onEarned;
            private readonly Action<bool> onClosed;
            private readonly Action<AdsorixError> onError;

            public ShowProxy(Action onEarned, Action<bool> onClosed, Action<AdsorixError> onError)
                : base("com.adsorix.sdk.RewardedAd$ShowCallback")
            {
                this.onEarned = onEarned;
                this.onClosed = onClosed;
                this.onError = onError;
            }

            public override AndroidJavaObject Invoke(string methodName, object[] args)
            {
                switch (methodName)
                {
                    case "onUserEarnedReward":
                        onEarned();
                        return null;
                    case "onClosed":
                        onClosed(Convert.ToBoolean(args[0]));
                        return null;
                    case "onError":
                        onError(ReadError(args[0]));
                        return null;
                    default:
                        return base.Invoke(methodName, args);
                }
            }
        }
    }
}
#endif
