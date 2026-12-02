// The C functions that Unity calls with DllImport (see IosBackend.cs). The work is done by AdsorixUnityBridge.swift; answers go back to
// the hidden Unity object "AdsorixCallbacks" with UnitySendMessage, as JSON texts (method OnNativeEvent).

#import <Foundation/Foundation.h>

// The header that Xcode makes from the Swift files of this plugin. Its name depends on the Unity version and on the target the Swift
// files are compiled into (UnityFramework since Unity 2019.3).
#if __has_include("UnityFramework/UnityFramework-Swift.h")
#import "UnityFramework/UnityFramework-Swift.h"
#elif __has_include("UnityFramework-Swift.h")
#import "UnityFramework-Swift.h"
#else
#import "Unity-iPhone-Swift.h"
#endif

extern "C" void UnitySendMessage(const char *objectName, const char *methodName, const char *message);

static NSString *AdsorixString(const char *text) {
    return text != NULL ? [NSString stringWithUTF8String:text] : nil;
}

extern "C" {

// 1 when the Swift SDK accepted the configuration, 0 when it did not. Sets up the way back to Unity on the first call.
int adsorix_unity_initialize(const char *configJson) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [AdsorixUnityBridge setEmitter:^(NSString *json) {
            UnitySendMessage("AdsorixCallbacks", "OnNativeEvent", json.UTF8String);
        }];
    });
    NSString *json = AdsorixString(configJson);
    return json != nil && [AdsorixUnityBridge initializeWithJson:json] ? 1 : 0;
}

void adsorix_unity_load(const char *requestId, const char *zoneKey, const char *userId) {
    NSString *identifier = AdsorixString(requestId);
    NSString *zone = AdsorixString(zoneKey);
    if (identifier == nil || zone == nil) {
        return;
    }
    [AdsorixUnityBridge loadWithId:identifier zoneKey:zone userId:AdsorixString(userId)];
}

void adsorix_unity_show(const char *requestId) {
    NSString *identifier = AdsorixString(requestId);
    if (identifier == nil) {
        return;
    }
    [AdsorixUnityBridge showWithId:identifier];
}

}
