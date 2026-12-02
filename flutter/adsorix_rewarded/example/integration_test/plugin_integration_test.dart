import 'dart:convert';
import 'dart:io';

import 'package:adsorix_rewarded/adsorix_rewarded.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// The player page the stub ad server serves. It keeps to the contract of the real one: the app calls `adsorixPlay(ad, meta)`, the page
/// answers through `AdsorixNative.onEvent`. This one claims the reward by itself a moment after it starts and then closes.
const _player = '''
<!doctype html><html><body><p>stub player</p><script>
window.adsorixPlay = function (ad, meta) {
  fetch('/record?device=' + encodeURIComponent(meta.device) + '&id=' + encodeURIComponent(ad.id));
  setTimeout(function () { AdsorixNative.onEvent(JSON.stringify({ adsorix: 1, type: 'reward' })); }, 150);
  setTimeout(function () { AdsorixNative.onEvent(JSON.stringify({ adsorix: 1, type: 'close' })); }, 500);
};
</script></body></html>
''';

String _ad({String id = 'ad-1'}) => jsonEncode({
      'id': id,
      'format': 'video',
      'placement': 'rewarded',
      'reward': {'name': 'Coins', 'amount': 50, 'claim': 'http://127.0.0.1:1/t/r/token', 'minSeconds': 5},
    });

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  final requests = <({String method, String path, String body, String? agent})>[];
  var serve = () => (status: 200, body: _ad());

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add((method: request.method, path: request.uri.toString(), body: body, agent: request.headers.value('user-agent')));
      final response = request.response;
      if (request.method == 'POST' && request.uri.path == '/v1/serve') {
        final answer = serve();
        response.statusCode = answer.status;
        response.headers.contentType = ContentType.json;
        response.write(answer.body);
      } else if (request.uri.path == '/rewarded/frame') {
        response.headers.contentType = ContentType.html;
        response.write(_player);
      } else {
        response.statusCode = 204;
      }
      await response.close();
    });
  });

  tearDownAll(() async => server.close(force: true));

  setUp(() async {
    requests.clear();
    serve = () => (status: 200, body: _ad());
    await Adsorix.initialize(
      AdsorixConfig(baseUrl: 'http://127.0.0.1:${server.port}', allowInsecure: true, deviceChecks: false),
    );
  });

  testWidgets('asks the ad server like a browser and says what the ad gives', (tester) async {
    final ad = await RewardedAd.load(zoneKey: 'ZONEKEY000000001', userId: 'player-7');
    expect(ad.reward, const Reward(name: 'Coins', amount: 50));
    final request = requests.singleWhere((r) => r.path == '/v1/serve');
    expect(request.method, 'POST');
    expect(request.agent, startsWith('Mozilla/5.0'));
    final body = jsonDecode(request.body) as Map<String, Object?>;
    expect(body['zone'], 'ZONEKEY000000001');
    expect(body['user'], 'player-7');
    expect(body['app'], isNotEmpty);
  });

  testWidgets('plays the ad, tells the app about the reward once, and completes when the visitor closes it', (tester) async {
    final ad = await RewardedAd.load(zoneKey: 'ZONEKEY000000001', userId: 'player-7');
    final rewards = <Reward>[];
    final earned = await ad.show(onUserEarnedReward: rewards.add).timeout(const Duration(seconds: 30));
    expect(earned, isTrue);
    expect(rewards, [const Reward(name: 'Coins', amount: 50)]);
    expect(requests.any((r) => r.path.startsWith('/record') && r.path.contains('id=ad-1')), isTrue);
  });

  testWidgets('an ad can be shown once', (tester) async {
    final ad = await RewardedAd.load(zoneKey: 'ZONEKEY000000001', userId: 'player-7');
    await ad.show().timeout(const Duration(seconds: 30));
    await expectLater(ad.show(), throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'not_available')));
  });

  testWidgets('says why there is no ad', (tester) async {
    serve = () => (status: 204, body: '');
    await expectLater(
      RewardedAd.load(zoneKey: 'ZONEKEY000000001'),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'no_fill')),
    );
    serve = () => (status: 500, body: '');
    await expectLater(
      RewardedAd.load(zoneKey: 'ZONEKEY000000001'),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'network')),
    );
  });

  testWidgets('refuses a zone or a player id that cannot be right, without asking the server', (tester) async {
    await expectLater(
      RewardedAd.load(zoneKey: 'short'),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'invalid_config')),
    );
    await expectLater(
      RewardedAd.load(zoneKey: 'ZONEKEY000000001', userId: 'has space'),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'invalid_config')),
    );
    expect(requests.where((r) => r.path == '/v1/serve'), isEmpty);
  });

  testWidgets('refuses a plain http address unless asked for development', (tester) async {
    await expectLater(
      Adsorix.initialize(const AdsorixConfig(baseUrl: 'http://ads.example')),
      throwsA(isA<AdsorixException>().having((e) => e.code, 'code', 'invalid_config')),
    );
  });
}
