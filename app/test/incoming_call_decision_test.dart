import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/calls/call_service.dart';

void main() {
  group('decideIncomingCall', () {
    test('কোনো কল না থাকলে handle', () {
      expect(
        decideIncomingCall(
          activeCallId: null,
          activePhase: null,
          incomingCallId: 'a',
          alreadyHandling: false,
        ),
        IncomingCallDecision.handle,
      );
    });

    test('একই কল আবার এলে duplicate, reject নয়', () {
      expect(
        decideIncomingCall(
          activeCallId: 'a',
          activePhase: CallPhase.incomingRinging,
          incomingCallId: 'a',
          alreadyHandling: false,
        ),
        IncomingCallDecision.ignoreDuplicate,
      );
    });

    test('প্রসেস চলাকালে একই কল এলে duplicate', () {
      expect(
        decideIncomingCall(
          activeCallId: null,
          activePhase: null,
          incomingCallId: 'a',
          alreadyHandling: true,
        ),
        IncomingCallDecision.ignoreDuplicate,
      );
    });

    test('অন্য কল চললে busy-reject', () {
      expect(
        decideIncomingCall(
          activeCallId: 'b',
          activePhase: CallPhase.inCall,
          incomingCallId: 'a',
          alreadyHandling: false,
        ),
        IncomingCallDecision.busyReject,
      );
    });

    test('আগের কল ended থাকলে নতুন কল handle', () {
      expect(
        decideIncomingCall(
          activeCallId: 'b',
          activePhase: CallPhase.ended,
          incomingCallId: 'a',
          alreadyHandling: false,
        ),
        IncomingCallDecision.handle,
      );
    });
  });
}
