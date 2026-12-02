import 'package:adsorix_rewarded/adsorix_rewarded.dart';
import 'package:flutter/material.dart';

/// A tiny game: watching a rewarded ad gives coins. The ad server, the placement and the player come from `--dart-define`s
/// (`flutter run --dart-define=ADSORIX_BASE_URL=http://10.0.2.2:4001 --dart-define=ADSORIX_ZONE=...`).
void main() => runApp(const SampleApp());

const _baseUrl = String.fromEnvironment('ADSORIX_BASE_URL', defaultValue: 'http://10.0.2.2:4001');
const _zone = String.fromEnvironment('ADSORIX_ZONE', defaultValue: 'YOUR_ZONE_KEY_16');
const _user = String.fromEnvironment('ADSORIX_USER', defaultValue: 'player-1');

class SampleApp extends StatelessWidget {
  const SampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Adsorix sample',
        theme: ThemeData(colorSchemeSeed: const Color(0xFF14B8A6), useMaterial3: true),
        home: const Game(),
      );
}

class Game extends StatefulWidget {
  const Game({super.key});

  @override
  State<Game> createState() => _GameState();
}

class _GameState extends State<Game> {
  int _coins = 0;
  String _status = 'Load an ad to begin.';
  RewardedAd? _ad;

  @override
  void initState() {
    super.initState();
    Adsorix.initialize(const AdsorixConfig(baseUrl: _baseUrl, allowInsecure: true));
  }

  Future<void> _load() async {
    setState(() => _status = 'Loading...');
    try {
      final ad = await RewardedAd.load(zoneKey: _zone, userId: _user);
      setState(() {
        _ad = ad;
        _status = 'Ready: ${ad.reward.amount} ${ad.reward.name}';
      });
    } on AdsorixException catch (e) {
      setState(() => _status = 'No ad: ${e.code}');
    }
  }

  Future<void> _show() async {
    final ad = _ad;
    if (ad == null) return;
    setState(() => _ad = null);
    try {
      final earned = await ad.show(
        onUserEarnedReward: (reward) => setState(() {
          _coins += reward.amount;
          _status = 'Earned ${reward.amount} ${reward.name}';
        }),
      );
      setState(() => _status = earned ? 'Thanks! Coins: $_coins' : 'Closed early, no reward.');
    } on AdsorixException catch (e) {
      setState(() => _status = 'Error: ${e.code}');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Coins: $_coins', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(_status, key: const Key('status')),
              const SizedBox(height: 24),
              FilledButton(onPressed: _load, child: const Text('Load an ad')),
              const SizedBox(height: 8),
              FilledButton.tonal(onPressed: _ad == null ? null : _show, child: const Text('Watch ad for coins')),
            ],
          ),
        ),
      );
}
