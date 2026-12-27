import 'package:cloud_firestore/cloud_firestore.dart';

int _ms(dynamic v) {
  if (v is Timestamp) return v.toDate().millisecondsSinceEpoch;
  if (v is DateTime) return v.millisecondsSinceEpoch;
  if (v is num) return v.toInt();
  return 0;
}

/// How long the two people actually talked, for showing to them.
/// Uses the server's start and end times. `endedSeconds` is a billing
/// number: short free calls store 0 there, so it is only a fallback.
/// The server's own delay in ending the call (`endDelayCreditMs`) is left out,
/// the same as in the price.
int talkSecondsFromCall(Map<String, dynamic> call) {
  final started = _ms(call['startedAt']) > 0
      ? _ms(call['startedAt'])
      : _ms(call['startedAtMs']);
  final ended =
      _ms(call['endedAt']) > 0 ? _ms(call['endedAt']) : _ms(call['endedAtMs']);
  if (started > 0 && ended >= started) {
    final talkMs = ended - started - _ms(call['endDelayCreditMs']);
    return talkMs > 0 ? talkMs ~/ 1000 : 0;
  }
  final billed = call['endedSeconds'];
  return billed is num && billed > 0 ? billed.toInt() : 0;
}
