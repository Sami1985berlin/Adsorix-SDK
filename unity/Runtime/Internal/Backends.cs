namespace AdsorixSDK.Internal
{
    /// <summary>Picks the backend for the platform the code is running on.</summary>
    internal static class Backends
    {
        internal static IBackend Create()
        {
#if UNITY_EDITOR
            // Whatever the build target is, the editor has no native SDK to call.
            return new StubBackend();
#elif UNITY_ANDROID
            return new AndroidBackend();
#elif UNITY_IOS
            return new IosBackend();
#else
            return new UnsupportedBackend();
#endif
        }
    }
}
