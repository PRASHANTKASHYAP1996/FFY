import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/services/call_mic_service.dart';

class _FakePhone implements CallMicBackend {
  bool allowed = true;
  bool refuses = false;
  bool running = false;
  bool onlyRinging = false;
  bool onScreen = true;
  String cancelCallId = '';
  int starts = 0;

  @override
  Future<bool> micAllowed() async => allowed;
  @override
  bool appOnScreen() => onScreen;
  @override
  Future<bool> isRunning() async => running;
  @override
  Future<bool> start() async {
    starts++;
    if (refuses) return false;
    return running = true;
  }

  @override
  Future<void> stop() async => running = false;
  @override
  Future<void> setOnlyRinging(bool value, String callId) async {
    onlyRinging = value;
    cancelCallId = callId;
  }
}

void main() {
  late _FakePhone phone;
  late CallMicService mic;

  setUp(() {
    phone = _FakePhone();
    mic = CallMicService.forTesting(phone);
  });

  test('it starts while ringing and the call takes it over', () async {
    await mic.startRinging('c1');
    expect(phone.running, true);
    expect(phone.onlyRinging, true);
    expect(phone.cancelCallId, 'c1', reason: 'cancelled if swiped away');

    await mic.startCall();
    expect(phone.starts, 1, reason: 'no gap: Home may already be pressed');
    expect(phone.onlyRinging, false);
    expect(phone.cancelCallId, '');

    await mic.stopRinging('c1');
    expect(phone.running, true, reason: 'the waiting page closing late');

    await mic.stopCall();
    expect(phone.running, false);
  });

  test('it stops when nobody answered', () async {
    await mic.startRinging('c1');
    await mic.stopRinging('c1');
    expect(phone.running, false);
    expect(phone.onlyRinging, false);
  });

  test('an old call does not stop the new one', () async {
    await mic.startRinging('c1');
    await mic.startRinging('c2');
    await mic.stopRinging('c1');
    await mic.stopCall();
    expect(phone.running, true);
    await mic.stopRinging('c2');
    expect(phone.running, false);
  });

  testWidgets('a forgotten ringing call cannot keep it on', (t) async {
    mic = CallMicService.forTesting(phone);
    await mic.startRinging('c1');
    expect(phone.running, true);
    await t.pump(CallMicService.ringingLimit);
    await t.pump();
    expect(phone.running, false);
  });

  test('a refused start is tried again when the app is back', () async {
    phone.refuses = true;
    await mic.startCall();
    expect(phone.running, false);
    phone.refuses = false;
    await mic.check();
    expect(phone.running, true);
  });

  test('one left behind by a closed app is stopped', () async {
    phone.running = true;
    await mic.check();
    expect(phone.running, false);
  });

  test('it is ready from the Answer tap, and stops if that fails', () async {
    await mic.startAnswering('c1');
    expect(phone.running, true);
    expect(phone.onlyRinging, true);
    expect(phone.cancelCallId, '', reason: 'not this phone\'s call to cancel');

    phone.onScreen = false;
    await mic.startCall();
    expect(phone.starts, 1);
    expect(phone.running, true);
    await mic.stopCall();

    phone.onScreen = true;
    await mic.startAnswering('c2');
    await mic.stopRinging('c2');
    expect(phone.running, false);
  });

  test('it waits for the app to be on screen', () async {
    phone.onScreen = false;
    await mic.startCall();
    expect(phone.starts, 0);
    phone.onScreen = true;
    await mic.check();
    expect(phone.running, true);
  });

  test('it never starts without the microphone permission', () async {
    phone.allowed = false;
    await mic.startRinging('c1');
    await mic.startCall();
    expect(phone.starts, 0);
    await mic.stopCall();
  });
}
