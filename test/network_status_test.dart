import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunebox/data/network_status.dart';

void main() {
  test('a failed probe turns it offline and a good one back', () async {
    var reachable = false;
    final status = NetworkStatus(probe: () async => reachable);
    var changes = 0;
    status.addListener(() => changes++);

    expect(await status.check(), isFalse);
    expect(status.online, isFalse);

    reachable = true;
    expect(await status.check(), isTrue);
    expect(status.online, isTrue);
    expect(changes, 2);
    status.dispose();
  });

  test('untilOnline waits for the network and answers at once when it is up',
      () async {
    var reachable = false;
    final status = NetworkStatus(probe: () async => reachable);
    await status.check();

    var resumed = false;
    unawaited(status.untilOnline().then((_) => resumed = true));
    await pumpEventQueue();
    expect(resumed, isFalse);

    reachable = true;
    await status.check();
    await pumpEventQueue();
    expect(resumed, isTrue);

    await status.untilOnline();
    status.dispose();
  });

  test('callers asking at once share one probe', () async {
    var probes = 0;
    final status = NetworkStatus(probe: () async {
      probes++;
      return true;
    });

    await Future.wait([status.check(), status.check(), status.check()]);

    expect(probes, 1);
    status.dispose();
  });

  test('assumeOnline never says offline', () async {
    final status = NetworkStatus.assumeOnline();
    expect(await status.check(), isTrue);
    expect(status.online, isTrue);
  });
}
