import 'package:adsorix_rewarded/adsorix_rewarded.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Dart side on its own, with the native side played by a script: what is sent to it, and what happens when it answers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  void native(Future<Object?> Function(MethodCall call) answer) {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(adsorixChannel, (call) {
      calls.add(call);
      return answer(call);
    });
  }

  /// The native side tells the app something (the way the real one does).
  Future<void> emit(String method, Map<String, Object?> arguments) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      adsorixChannel.name,
      adsorixChannel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
  }

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(adsorixChannel, null));

  test('passes the configuration on, with the consent', () async {
    native((call) async => null);
    await Adsorix.initialize(
      const AdsorixConfig(
        baseUrl: 'https://ads.example',
        deviceChecks: false,
        consent: Consent(gdprApplies: true, tcString: 'CPxyz', advertising: true),
        advertisingId: '38400000-8cf0-11bd-b23e-10b96e40000d',
      ),
    );
    expect(calls.single.method, 'initialize');
    expect(calls.single.arguments, {
      'baseUrl': 'https://ads.example',
      'allowInsecure': false,
      'deviceChecks': false,
      'consent': {'gdprApplies': true, 'tcString': 'CPxyz', 'childDirected': false, 'advertising': true},
      'advertisingId': '38400000-8cf0-11bd-b23e-10b96e40000d',
    });
  });

  test('turns a native error into an AdsorixException with the same code', () async {
    native((call) async => throw PlatformException(code: 'no_fill', message: 'there is no ad for now'));
    await expectLater(
      RewardedAd.load(zoneKey: 'ZONEKEY000000001'),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'no_fill')),
    );
  });

  test('loads an ad, shows it, tells about the reward and completes with what the visitor earned', () async {
    native((call) async => call.method == 'load' ? {'id': 'ad-9', 'name': 'Gems', 'amount': 3} : null);
    final ad = await RewardedAd.load(zoneKey: 'ZONEKEY000000001', userId: 'anna');
    expect(calls.single.arguments, {'zone': 'ZONEKEY000000001', 'user': 'anna'});
    expect(ad.reward, const Reward(name: 'Gems', amount: 3));

    final rewards = <Reward>[];
    final done = ad.show(onUserEarnedReward: rewards.add);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'show');
    expect(calls.last.arguments, {'id': 'ad-9'});
    await emit('onReward', {'id': 'ad-9'});
    await emit('onReward', {'id': 'ad-other'}); // another ad's news is not ours
    await emit('onClosed', {'id': 'ad-9', 'earned': true});
    expect(await done, isTrue);
    expect(rewards, [const Reward(name: 'Gems', amount: 3)]);
  });

  test('completes with false when the visitor leaves early, and with an error when the player fails', () async {
    native((call) async => call.method == 'load' ? {'id': 'ad-1', 'name': 'Coins', 'amount': 5} : null);
    final early = await RewardedAd.load(zoneKey: 'ZONEKEY000000001');
    final first = early.show();
    await Future<void>.delayed(Duration.zero);
    await emit('onClosed', {'id': 'ad-1', 'earned': false});
    expect(await first, isFalse);

    native((call) async => call.method == 'load' ? {'id': 'ad-2', 'name': 'Coins', 'amount': 5} : null);
    final broken = await RewardedAd.load(zoneKey: 'ZONEKEY000000001');
    final second = broken.show();
    await Future<void>.delayed(Duration.zero);
    final failure = expectLater(second, throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'player_failed')));
    await emit('onError', {'id': 'ad-2', 'code': 'player_failed', 'message': 'could not load'});
    await failure;
  });

  test('refuses to show an ad twice and does not ask the native side again', () async {
    native((call) async => call.method == 'load' ? {'id': 'ad-3', 'name': 'Coins', 'amount': 5} : null);
    final ad = await RewardedAd.load(zoneKey: 'ZONEKEY000000001');
    final first = ad.show();
    await Future<void>.delayed(Duration.zero);
    await expectLater(ad.show(), throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'not_available')));
    expect(calls.where((c) => c.method == 'show'), hasLength(1));
    await emit('onClosed', {'id': 'ad-3', 'earned': false});
    await first;
  });
}
