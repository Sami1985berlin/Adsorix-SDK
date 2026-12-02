/// Rewarded ads from Adsorix for Flutter apps (Android and iOS).
///
/// ```dart
/// await Adsorix.initialize(const AdsorixConfig());
/// final ad = await RewardedAd.load(zoneKey: 'YOUR_ZONE_KEY', userId: 'player-7');
/// final earned = await ad.show(onUserEarnedReward: (reward) => print('+${reward.amount} ${reward.name}'));
/// ```
///
/// The page the visitor watches is the same player as on the web; the plugin only opens it. `onUserEarnedReward` lets the app show
/// the reward at once; if the placement has a callback address, Adsorix also tells **your server** with a signed call, which is the
/// one to trust before giving anything of value.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the visitor agreed to. Without [advertising] no advertising identifier is ever sent.
class Consent {
  const Consent({
    this.gdprApplies,
    this.tcString,
    this.childDirected = false,
    this.advertising = false,
  });

  /// The IAB TCF values, when the app has a consent platform.
  final bool? gdprApplies;
  final String? tcString;

  /// True for an app aimed at children: nothing that recognises the visitor is used then.
  final bool childDirected;

  /// The visitor agreed to be recognised for advertising (this is what allows the advertising ID to be sent).
  final bool advertising;

  Map<String, Object?> toMap() => {
        'gdprApplies': gdprApplies,
        'tcString': tcString,
        'childDirected': childDirected,
        'advertising': advertising,
      };
}

/// What the app tells the plugin once, when it starts.
class AdsorixConfig {
  const AdsorixConfig({
    this.baseUrl = 'https://ads.adsorix.com',
    this.allowInsecure = false,
    this.deviceChecks = true,
    this.consent = const Consent(),
    this.advertisingId,
  });

  /// Address of the Adsorix ad server. Must be https; plain http is only accepted with [allowInsecure] (development).
  final String baseUrl;

  /// Accept an http [baseUrl]. Never switch this on in a released app.
  final bool allowInsecure;

  /// Tell the server whether this looks like an emulator, a rooted phone or a side-loaded app when a reward is claimed. The server
  /// does not give rewards for such claims. Switch off only for tests on an emulator.
  final bool deviceChecks;

  final Consent consent;

  /// The advertising ID (GAID on Android, IDFA on iOS), if the app has it. On iOS pass it only after the visitor allowed tracking. It is only sent with [Consent.advertising].
  final String? advertisingId;

  Map<String, Object?> toMap() => {
        'baseUrl': baseUrl,
        'allowInsecure': allowInsecure,
        'deviceChecks': deviceChecks,
        'consent': consent.toMap(),
        'advertisingId': advertisingId,
      };
}

/// What a rewarded ad gives, as set for the placement in the Adsorix panel.
@immutable
class Reward {
  const Reward({required this.name, required this.amount});

  final String name;
  final int amount;

  @override
  bool operator ==(Object other) => other is Reward && other.name == name && other.amount == amount;

  @override
  int get hashCode => Object.hash(name, amount);

  @override
  String toString() => 'Reward($amount $name)';
}

/// Why something did not work. [message] is for developers (logs), not for visitors.
class AdsorixException implements Exception {
  AdsorixException(this.code, this.message);

  /// One of: `invalid_config`, `no_fill` (no ad for now), `network`, `expired`, `not_available`, `player_failed`.
  final String code;
  final String message;

  @override
  String toString() => 'AdsorixException($code: $message)';
}

/// The channel to the native SDK. Visible so that tests can stand in for it.
@visibleForTesting
const MethodChannel adsorixChannel = MethodChannel('adsorix_rewarded');

/// Entry point: call [initialize] once, before loading ads.
class Adsorix {
  const Adsorix._();

  static Future<void> initialize([AdsorixConfig config = const AdsorixConfig()]) async {
    _RewardedEvents.ensureListening();
    try {
      await adsorixChannel.invokeMethod<void>('initialize', config.toMap());
    } on PlatformException catch (e) {
      throw AdsorixException(e.code, e.message ?? 'initialize failed');
    }
  }
}

/// A rewarded ad: the visitor chooses to watch it and gets something in return.
class RewardedAd {
  RewardedAd._(this._id, this.reward);

  final String _id;

  /// What watching this ad gives.
  final Reward reward;

  bool _shown = false;

  /// Asks for an ad. [userId] is who is playing, in your own system: it comes back to your server with the reward, so it can say who
  /// to give it to (letters, digits and `_ . : @ -`, up to 64 characters). It is required when the placement calls your server.
  static Future<RewardedAd> load({required String zoneKey, String? userId}) async {
    _RewardedEvents.ensureListening();
    try {
      final result = await adsorixChannel.invokeMapMethod<String, Object?>('load', {'zone': zoneKey, 'user': userId});
      return RewardedAd._(
        result!['id']! as String,
        Reward(name: result['name']! as String, amount: result['amount']! as int),
      );
    } on PlatformException catch (e) {
      throw AdsorixException(e.code, e.message ?? 'load failed');
    }
  }

  /// Opens the player. Completes when the visitor closes it, with whether the reward was earned. An ad can be shown once.
  Future<bool> show({void Function(Reward reward)? onUserEarnedReward}) {
    if (_shown) return Future.error(AdsorixException('not_available', 'this ad was shown already'));
    _shown = true;
    final session = _ShowSession(onUserEarnedReward, reward);
    _RewardedEvents.sessions[_id] = session;
    adsorixChannel.invokeMethod<void>('show', {'id': _id}).catchError((Object error) {
      _RewardedEvents.sessions.remove(_id);
      if (!session.done.isCompleted) {
        session.done.completeError(
          error is PlatformException ? AdsorixException(error.code, error.message ?? 'show failed') : error,
        );
      }
    });
    return session.done.future;
  }
}

class _ShowSession {
  _ShowSession(this.onReward, this.reward);

  final void Function(Reward)? onReward;
  final Reward reward;
  final Completer<bool> done = Completer<bool>();
}

/// What the native side tells the app while an ad is on the screen.
class _RewardedEvents {
  static final Map<String, _ShowSession> sessions = {};
  static bool _listening = false;

  static void ensureListening() {
    if (_listening) return;
    _listening = true;
    adsorixChannel.setMethodCallHandler((call) async {
      final args = (call.arguments as Map<Object?, Object?>?) ?? const {};
      final id = args['id'] as String?;
      final session = id == null ? null : sessions[id];
      if (session == null) return;
      switch (call.method) {
        case 'onReward':
          session.onReward?.call(session.reward);
        case 'onClosed':
          sessions.remove(id);
          if (!session.done.isCompleted) session.done.complete(args['earned'] == true);
        case 'onError':
          sessions.remove(id);
          if (!session.done.isCompleted) {
            session.done.completeError(AdsorixException('${args['code']}', '${args['message']}'));
          }
      }
    });
  }
}
