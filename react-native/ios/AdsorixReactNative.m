#import <React/RCTBridgeModule.h>
#import <React/RCTEventEmitter.h>

// The module itself is written in Swift (AdsorixReactNative.swift); this file only tells React Native what it offers.
@interface RCT_EXTERN_MODULE(AdsorixReactNative, RCTEventEmitter)

RCT_EXTERN_METHOD(initialize:(NSDictionary *)config
                  resolver:(RCTPromiseResolveBlock)resolve
                  rejecter:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(load:(NSString *)zoneKey
                  userId:(NSString *)userId
                  resolver:(RCTPromiseResolveBlock)resolve
                  rejecter:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(show:(NSString *)adId
                  resolver:(RCTPromiseResolveBlock)resolve
                  rejecter:(RCTPromiseRejectBlock)reject)

@end
