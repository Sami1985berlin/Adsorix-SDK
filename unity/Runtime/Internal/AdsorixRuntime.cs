using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using UnityEngine;

namespace AdsorixSDK.Internal
{
    /// <summary>
    /// The one hidden GameObject of the SDK. It does three things: it runs work handed over from native threads on the Unity main thread,
    /// it runs the timers of the editor stub, and (on iOS) it is the receiver of UnitySendMessage, which is why its name is fixed.
    /// </summary>
    internal sealed class AdsorixRuntime : MonoBehaviour
    {
        /// <summary>The name AdsorixUnityBridge.mm sends its messages to. Change both or neither.</summary>
        internal const string ObjectName = "AdsorixCallbacks";

        private static AdsorixRuntime instance;
        private readonly ConcurrentQueue<Action> queue = new ConcurrentQueue<Action>();
        private readonly List<Timer> timers = new List<Timer>();

        private sealed class Timer
        {
            public float DueAt;
            public Action Run;
        }

        /// <summary>Creates the object. Must be called on the main thread (Adsorix.Initialize does).</summary>
        internal static void Ensure()
        {
            if (instance != null) return;
            var go = new GameObject(ObjectName);
            go.hideFlags = HideFlags.HideInHierarchy;
            DontDestroyOnLoad(go);
            instance = go.AddComponent<AdsorixRuntime>();
        }

        /// <summary>Runs <paramref name="work"/> on the Unity main thread, from any thread. Never runs it inside the call.</summary>
        internal static void Post(Action work)
        {
            if (instance == null)
            {
                Debug.LogError("[Adsorix] Adsorix.Initialize was not called on the main thread; a callback was dropped.");
                return;
            }
            instance.queue.Enqueue(work);
        }

        /// <summary>Runs <paramref name="work"/> on the main thread after <paramref name="seconds"/> of real time. Main thread only.</summary>
        internal static void After(float seconds, Action work)
        {
            if (instance == null) return;
            instance.timers.Add(new Timer { DueAt = Time.unscaledTime + seconds, Run = work });
        }

        private void Update()
        {
            Action work;
            // One pass over what is queued now: work that posts more work runs on the next frame, so a loop cannot freeze the game.
            int pending = queue.Count;
            while (pending-- > 0 && queue.TryDequeue(out work)) Run(work);

            for (int i = 0; i < timers.Count;)
            {
                if (timers[i].DueAt <= Time.unscaledTime)
                {
                    Action due = timers[i].Run;
                    timers.RemoveAt(i);
                    Run(due);
                }
                else
                {
                    i++;
                }
            }
        }

        private static void Run(Action work)
        {
            try
            {
                work();
            }
            catch (Exception e)
            {
                // The game's own callback failed: say so, and keep the SDK alive for the next one.
                Debug.LogException(e);
            }
        }

        private void OnDestroy()
        {
            if (instance == this) instance = null;
        }

#if UNITY_IOS && !UNITY_EDITOR
        /// <summary>Called by UnitySendMessage from AdsorixUnityBridge.mm, on the main thread.</summary>
        [UnityEngine.Scripting.Preserve] // called by name from native code: a code stripper cannot see the caller
        private void OnNativeEvent(string json)
        {
            IosBackend.Dispatch(json);
        }
#endif
    }
}
