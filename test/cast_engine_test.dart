import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunebox/core/audio/cast_engine.dart';

void main() {
  final engine = CastEngine.instance;

  Future<int> heard(void Function() action) async {
    var count = 0;
    final sub = engine.changes.listen((_) => count++);
    action();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    return count;
  }

  setUp(() {
    engine.state = CastPlayerState.paused;
    engine.takeProgress(const Duration(seconds: 30), const Duration(minutes: 3));
  });

  // The SDK ticks twice a second whatever the state; each tick used to
  // republish the media session, all through a paused session.
  test('a paused tick at the same second tells no one', () async {
    expect(
      await heard(() => engine.takeProgress(
          const Duration(seconds: 30), const Duration(minutes: 3))),
      0,
    );
  });

  test('a playing tick where extrapolation already was tells no one',
      () async {
    engine.state = CastPlayerState.playing;
    expect(
      await heard(() => engine.takeProgress(
          const Duration(seconds: 30, milliseconds: 400),
          const Duration(minutes: 3))),
      0,
    );
  });

  test('a jump is heard: someone sought on the receiver', () async {
    expect(
      await heard(() => engine.takeProgress(
          const Duration(seconds: 90), const Duration(minutes: 3))),
      1,
    );
    expect(engine.position, const Duration(seconds: 90));
  });

  test('a new length is heard', () async {
    expect(
      await heard(() => engine.takeProgress(
          const Duration(seconds: 30), const Duration(minutes: 4))),
      1,
    );
    expect(engine.duration, const Duration(minutes: 4));
  });

  group('what the receiver and the speaker report back', () {
    Future<List<CastRemoteCommand>> commandsFor(Object? argument) async {
      final heard = <CastRemoteCommand>[];
      final sub = engine.commands.listen(heard.add);
      await engine.onControl(MethodCall('command', argument));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      return heard;
    }

    // A voice "next" on a Nest reaches the receiver, which can only pass it
    // back: the queue is on the phone.
    test('a jump from the receiver becomes a queue command', () async {
      expect(await commandsFor('next'), [CastRemoteCommand.next]);
      expect(await commandsFor('previous'), [CastRemoteCommand.previous]);
    });

    test('anything else on the channel is ignored', () async {
      expect(await commandsFor('shuffle'), isEmpty);
      expect(await commandsFor(null), isEmpty);
    });

    test('the speaker reporting its level is taken as the volume', () async {
      await engine.onControl(const MethodCall('volume', 0.35));
      expect(engine.volume.value, 0.35);
      await engine.onControl(const MethodCall('volume', 1));
      expect(engine.volume.value, 1.0);
    });
  });
}
