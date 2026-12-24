import 'dart:async';

import '../language_service.dart';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../profiles.dart';
import '../time_format.dart';

/// কলের ধাপ।
enum CallPhase {
  /// আমি কল করেছি, অন্য জন ধরার অপেক্ষা।
  outgoingRinging,

  /// অন্য জন কল করেছে, আমার সিদ্ধান্তের অপেক্ষা।
  incomingRinging,

  /// ধরা হয়েছে, সংযোগ তৈরি হচ্ছে।
  connecting,

  /// কথা চলছে।
  inCall,

  /// কল শেষ (কারণ endReason-এ)।
  ended,
}

/// ইনকামিং কল এলে কী করা হবে।
enum IncomingCallDecision { handle, ignoreDuplicate, busyReject }

/// একই কল Realtime, FCM ও startup scan — একাধিক পথে আসতে পারে।
/// নিজের চলমান কলটাই আবার এলে সেটা duplicate, ব্যস্ত নয়; আগের
/// কল শেষ (ended) হয়ে পর্দায় থাকলেও নতুন কল নেওয়া যায়। শুধু
/// অন্য একটি সত্যিকারের চলমান কল থাকলেই busy-reject হয়।
IncomingCallDecision decideIncomingCall({
  required String? activeCallId,
  required CallPhase? activePhase,
  required String incomingCallId,
  required bool alreadyHandling,
}) {
  if (alreadyHandling || activeCallId == incomingCallId) {
    return IncomingCallDecision.ignoreDuplicate;
  }
  if (activeCallId == null || activePhase == CallPhase.ended) {
    return IncomingCallDecision.handle;
  }
  return IncomingCallDecision.busyReject;
}

/// একটি চলমান কলের অবস্থা। CallScreen এটা শুনে পর্দা বদলায়।
class CallSession extends ChangeNotifier {
  CallSession({
    required this.callId,
    required this.otherUserId,
    required this.otherName,
    required this.isCaller,
    this.otherAvatarUrl,
    this.conversationId,
    this.isVideo = false,
    required this.phase,
  }) : speakerOn = isVideo;

  final String callId;
  final String otherUserId;
  final String otherName;
  final String? otherAvatarUrl;
  final String? conversationId;
  final bool isCaller;

  /// ভিডিও কল কিনা (calls.is_video)।
  final bool isVideo;

  CallPhase phase;
  DateTime? connectedAt;
  bool muted = false;

  /// ভিডিও কলে ডিফল্টে লাউডস্পিকার, ভয়েস কলে কানের স্পিকার।
  bool speakerOn;

  /// আমার ক্যামেরা চালু আছে কিনা (ভিডিও কলে)।
  bool cameraOn = true;

  /// আমার নিজের ভিডিও আছে কিনা (ক্যামেরা অনুমতি না পেলে false)।
  bool hasLocalVideo = false;

  /// নিজের ও অন্য পক্ষের media stream (ভিডিও পর্দার জন্য)।
  MediaStream? localStream;
  MediaStream? remoteStream;

  /// কল শেষের কারণ বাংলায় (যেমন "কল কেটে দেওয়া হয়েছে")।
  String? endReason;

  void update(void Function() change) {
    change();
    notifyListeners();
  }
}

/// কল শুরু/ধরতে ব্যর্থ হলে বাংলায় কারণসহ।
class CallException implements Exception {
  CallException(this.message, {this.cameraDenied = false});
  final String message;

  /// ক্যামেরার অনুমতি না পাওয়ায় ব্যর্থ হলে true — তখন শুধু শব্দে
  /// কল করার/ধরার প্রস্তাব দেওয়া যায়।
  final bool cameraDenied;
  @override
  String toString() => message;
}

/// ১:১ ভয়েস ও ভিডিও কল (রোডম্যাপ ধাপ ঙ, WebRTC)।
///
/// সিগন্যালিং Supabase দিয়ে: calls টেবিলে অবস্থা, call_signals টেবিলে
/// offer/answer/ICE (Realtime)। ইনকামিং কল আসে Realtime (অ্যাপ খোলা
/// থাকলে) অথবা FCM নোটিফিকেশন (অ্যাপ পেছনে/বন্ধ থাকলে) দিয়ে।
/// STUN হিসেবে Google-এর পাবলিক STUN; সঙ্গে Metered TURN
/// (v1.19.0) — কঠিন NAT-এর পেছনেও কল যাতে যায়। TURN
/// credentials সার্ভার (Edge Function turn-credentials) থেকে
/// আসে, অ্যাপে গোপন চাবি থাকে না; ব্যর্থ হলে STUN-only
/// fallback (docs/CALLS.md)।
class CallService {
  CallService._();
  static final CallService instance = CallService._();

  /// চলমান কল, না থাকলে null। main.dart এটা শুনে CallScreen খোলে।
  final ValueNotifier<CallSession?> activeCall = ValueNotifier(null);

  static const _stunOnly = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ],
  };

  /// Google STUN + সার্ভার থেকে আনা Metered TURN মিলিয়ে
  /// iceServers। যেকোনো ব্যর্থতায় STUN-only fallback —
  /// TURN না পেলেও কল আগের মতোই চলবে।
  Future<Map<String, dynamic>> _fetchIceServers() async {
    try {
      final response = await _client.functions
          .invoke('turn-credentials')
          .timeout(const Duration(seconds: 5));
      final data = response.data;
      if (data is Map && data['iceServers'] is List) {
        final servers = <Map<String, dynamic>>[
          {'urls': 'stun:stun.l.google.com:19302'},
          {'urls': 'stun:stun1.l.google.com:19302'},
        ];
        for (final entry in data['iceServers'] as List) {
          if (entry is Map && entry['urls'] is String) {
            servers.add({
              'urls': entry['urls'],
              if (entry['username'] is String)
                'username': entry['username'],
              if (entry['credential'] is String)
                'credential': entry['credential'],
            });
          }
        }
        if (servers.length > 2) return {'iceServers': servers};
      }
    } catch (_) {
      // TURN না পেলে STUN-only।
    }
    return _stunOnly;
  }

  String? _myId;
  RealtimeChannel? _incomingChannel;
  bool _fcmListenersReady = false;

  // চলমান কলের যন্ত্রপাতি।
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  StreamSubscription<List<Map<String, dynamic>>>? _signalsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _callRowSub;
  Timer? _ringTimeout;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingIce = [];
  final Set<String> _seenSignalIds = {};

  /// যেসব ইনকামিং কল এখন প্রসেস হচ্ছে (duplicate পথ ঠেকাতে)।
  final Set<String> _handlingIncomingIds = {};

  SupabaseClient get _client => Supabase.instance.client;

  /// লগইনের পর ডাকা হয়: ইনকামিং কলের জন্য কান পাতে।
  Future<void> initForCurrentUser() async {
    final me = _client.auth.currentUser;
    if (me == null || _myId == me.id) return;
    await disposeForLogout();
    _myId = me.id;

    // অ্যাপ খোলা থাকলে Realtime দিয়ে ইনকামিং কল আসে।
    _incomingChannel = _client
        .channel('incoming-calls-${me.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'calls',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'callee_id',
            value: me.id,
          ),
          callback: (payload) =>
              unawaited(_onIncomingCallRow(payload.newRecord)),
        )
        .subscribe();

    if (!_fcmListenersReady) {
      _fcmListenersReady = true;
      // অ্যাপ খোলা থাকলে FCM data মেসেজ (Realtime-এর বিকল্প পথ)।
      FirebaseMessaging.onMessage.listen((message) {
        if (message.data['type'] == 'incoming_call') {
          unawaited(_onIncomingCallData(message.data));
        }
      });
      // নোটিফিকেশনে চাপ দিয়ে অ্যাপ খুললে।
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        if (message.data['type'] == 'incoming_call') {
          unawaited(_onIncomingCallData(message.data));
        }
      });
      // অ্যাপ বন্ধ অবস্থায় নোটিফিকেশনে চাপ দিয়ে খুললে।
      try {
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (initial != null && initial.data['type'] == 'incoming_call') {
          unawaited(_onIncomingCallData(initial.data));
        }
      } catch (_) {
        // FCM না চললেও Realtime পথ আছে।
      }
    }

    // অ্যাপ খোলার আগেই আসা, এখনো বাজছে এমন কল থাকলে দেখানো হয়।
    await _checkPendingRingingCall();
  }

  /// লগআউটের আগে ডাকা হয়।
  Future<void> disposeForLogout() async {
    _myId = null;
    final channel = _incomingChannel;
    _incomingChannel = null;
    if (channel != null) {
      try {
        await _client.removeChannel(channel);
      } catch (_) {}
    }
    if (activeCall.value != null) {
      await _finish(endReason: L.s('কল শেষ হয়েছে'), updateStatus: 'ended');
    }
  }

  Future<void> _checkPendingRingingCall() async {
    final me = _client.auth.currentUser;
    if (me == null || activeCall.value != null) return;
    try {
      final cutoff = DateTime.now()
          .toUtc()
          .subtract(const Duration(seconds: 50))
          .toIso8601String();
      final rows = await _client
          .from('calls')
          .select()
          .eq('callee_id', me.id)
          .eq('status', 'ringing')
          .gte('created_at', cutoff)
          .order('created_at', ascending: false)
          .limit(1);
      if (rows.isNotEmpty) {
        await _onIncomingCallRow(rows.first);
      }
    } catch (_) {
      // না পেলেও অ্যাপ চলবে।
    }
  }

  Future<void> _onIncomingCallData(Map<String, dynamic> data) async {
    final callId = data['call_id'] as String?;
    if (callId == null || callId.isEmpty) return;
    if (activeCall.value?.callId == callId) return;
    try {
      final row = await _client
          .from('calls')
          .select()
          .eq('id', callId)
          .maybeSingle();
      if (row != null) await _onIncomingCallRow(row);
    } catch (_) {}
  }

  Future<void> _onIncomingCallRow(Map<String, dynamic> row) async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    if (row['status'] != 'ringing' || row['callee_id'] != me.id) return;
    final incomingId = row['id'] as String;
    // await-এর আগেই synchronously claim করা হয়, যাতে Realtime/FCM/
    // startup scan একই কল একসঙ্গে আনলে দ্বিতীয়টা duplicate হিসেবে
    // বাদ যায় — আগে দ্বিতীয়টা নিজের কলকেই ব্যস্ত ভেবে reject করত।
    final decision = decideIncomingCall(
      activeCallId: activeCall.value?.callId,
      activePhase: activeCall.value?.phase,
      incomingCallId: incomingId,
      alreadyHandling: _handlingIncomingIds.contains(incomingId),
    );
    if (decision == IncomingCallDecision.ignoreDuplicate) return;
    if (decision == IncomingCallDecision.busyReject) {
      // অন্য কল সত্যিই চললে নতুন কল কেটে দেওয়া হয়। status শর্ত
      // দেওয়া আছে যাতে ধরা হয়ে যাওয়া কল ভুলে reject না হয়।
      try {
        await _client
            .from('calls')
            .update({
              'status': 'rejected',
              'ended_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', incomingId)
            .eq('status', 'ringing');
      } catch (_) {}
      return;
    }
    _handlingIncomingIds.add(incomingId);
    try {
      await _presentIncomingCall(row, incomingId);
    } finally {
      _handlingIncomingIds.remove(incomingId);
    }
  }

  Future<void> _presentIncomingCall(
    Map<String, dynamic> row,
    String incomingId,
  ) async {
    final callerId = row['caller_id'] as String;
    var callerName = 'SBD';
    String? callerAvatarUrl;
    try {
      final profileRows = await fetchProfilesByIds([callerId]);
      final profile = profileRows.isEmpty ? null : profileRows.first;
      callerName = profile?['display_name'] as String? ?? callerName;
      callerAvatarUrl = profile?['avatar_url'] as String?;
    } catch (_) {}
    // নাম আনতে আনতে অন্য কল শুরু হয়ে গেলে আর দেখানো হয় না;
    // আগের কল শেষের পর্দায় থাকলে সেটা সরিয়ে নতুনটা দেখানো হয়।
    final active = activeCall.value;
    if (active != null && active.phase != CallPhase.ended) return;
    if (active != null) activeCall.value = null;
    final session = CallSession(
      callId: incomingId,
      otherUserId: callerId,
      otherName: callerName,
      otherAvatarUrl: callerAvatarUrl,
      conversationId: row['conversation_id'] as String?,
      isCaller: false,
      isVideo: row['is_video'] == true,
      phase: CallPhase.incomingRinging,
    );
    activeCall.value = session;
    _watchCallRow(session);
    _startRingTimeout(session);
  }

  /// ১:১ চ্যাট থেকে কল শুরু করা হয়।
  Future<void> startOutgoingCall({
    required String otherUserId,
    required String otherName,
    String? otherAvatarUrl,
    String? conversationId,
    bool isVideo = false,
  }) async {
    final me = _client.auth.currentUser;
    if (me == null) throw CallException(L.s('আগে লগইন করুন।'));
    final active = activeCall.value;
    if (active != null && active.phase != CallPhase.ended) {
      throw CallException(L.s('আরেকটি কল চলছে।'));
    }
    if (active != null) activeCall.value = null;
    await _ensureMicPermission();
    if (isVideo) await _ensureCameraPermission();
    final Map<String, dynamic> row;
    try {
      row = await _client
          .from('calls')
          .insert({
            'caller_id': me.id,
            'callee_id': otherUserId,
            'conversation_id': conversationId,
            'status': 'ringing',
            'is_video': isVideo,
          })
          .select()
          .single();
    } catch (e) {
      final text = e.toString().toLowerCase();
      if (text.contains('rate_limit_calls')) {
        throw CallException(
          L.s('অনেকবার কল করা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।'),
        );
      }
      if (text.contains('blocked')) {
        throw CallException(L.s('কল করা যাচ্ছে না।'));
      }
      throw CallException(L.s('কল শুরু করা যায়নি। ইন্টারনেট সংযোগ দেখুন।'));
    }
    final session = CallSession(
      callId: row['id'] as String,
      otherUserId: otherUserId,
      otherName: otherName,
      otherAvatarUrl: otherAvatarUrl,
      conversationId: conversationId,
      isCaller: true,
      isVideo: isVideo,
      phase: CallPhase.outgoingRinging,
    );
    activeCall.value = session;
    _watchCallRow(session);
    _startRingTimeout(session);
    try {
      await _setupPeerConnection(session);
      final offer = await _pc!.createOffer();
      await _pc!.setLocalDescription(offer);
      await _sendSignal(session, 'offer', {
        'sdp': offer.sdp,
        'type': offer.type,
      });
    } catch (_) {
      await _finish(
        endReason: L.s('কল শুরু করা যায়নি'),
        updateStatus: 'ended',
      );
    }
  }

  /// ইনকামিং কল ধরা হয়। ভিডিও কলে ক্যামেরার অনুমতি না থাকলে
  /// [voiceOnly] দিয়ে শুধু শব্দে ধরা যায় (আমার ভিডিও যাবে না)।
  Future<void> acceptCall({bool voiceOnly = false}) async {
    final session = activeCall.value;
    if (session == null || session.phase != CallPhase.incomingRinging) return;
    await _ensureMicPermission();
    if (session.isVideo && !voiceOnly) await _ensureCameraPermission();
    if (voiceOnly) {
      session.update(() {
        session.cameraOn = false;
        session.speakerOn = false;
      });
    }
    session.update(() => session.phase = CallPhase.connecting);
    _ringTimeout?.cancel();
    try {
      // answered_at থেকে হিস্টোরিতে কথা বলার দৈর্ঘ্য হিসাব হয়।
      await _client
          .from('calls')
          .update({
            'status': 'accepted',
            'answered_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', session.callId);
      await _setupPeerConnection(session);
      // সিগন্যাল stream আগেই চালু করা হয়েছে _setupPeerConnection-এ;
      // আগে থেকে জমা offer/ICE এখন আনা হয়।
      final signals = await _client
          .from('call_signals')
          .select()
          .eq('call_id', session.callId)
          .neq('from_user', _myId!)
          .order('created_at', ascending: true);
      for (final signal in signals) {
        await _handleSignal(session, signal);
      }
    } catch (_) {
      await _finish(endReason: L.s('সংযোগ করা যায়নি'), updateStatus: 'ended');
    }
  }

  /// ইনকামিং কল কেটে দেওয়া হয়।
  Future<void> rejectCall() async {
    final session = activeCall.value;
    if (session == null) return;
    await _finish(
      endReason: L.s('কল কেটে দেওয়া হয়েছে'),
      updateStatus: 'rejected',
    );
  }

  /// চলমান/বাজতে থাকা কল শেষ করা হয় (দুই দিক থেকেই)।
  Future<void> endCall() async {
    final session = activeCall.value;
    if (session == null) return;
    await _finish(endReason: L.s('কল শেষ হয়েছে'), updateStatus: 'ended');
  }

  void toggleMute() {
    final session = activeCall.value;
    if (session == null) return;
    final muted = !session.muted;
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = !muted;
    }
    session.update(() => session.muted = muted);
  }

  Future<void> toggleSpeaker() async {
    final session = activeCall.value;
    if (session == null) return;
    final speakerOn = !session.speakerOn;
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
    session.update(() => session.speakerOn = speakerOn);
  }

  Future<void> _ensureMicPermission() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      throw CallException(
        L.s(
          'কলের জন্য মাইক্রোফোনের অনুমতি লাগবে। ফোনের সেটিংস থেকে SBD-কে অনুমতি দিন।',
        ),
      );
    }
  }

  Future<void> _ensureCameraPermission() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      throw CallException(
        L.s(
          'ভিডিও কলের জন্য ক্যামেরার অনুমতি লাগবে। ফোনের সেটিংস থেকে SBD-কে অনুমতি দিন, অথবা শুধু শব্দে কল করুন।',
        ),
        cameraDenied: true,
      );
    }
  }

  /// ভিডিও কলে নিজের ক্যামেরা চালু/বন্ধ করা হয়।
  void toggleCamera() {
    final session = activeCall.value;
    if (session == null || !session.hasLocalVideo) return;
    final cameraOn = !session.cameraOn;
    for (final track in _localStream?.getVideoTracks() ?? []) {
      track.enabled = cameraOn;
    }
    session.update(() => session.cameraOn = cameraOn);
  }

  /// সামনের/পেছনের ক্যামেরা বদলানো হয়।
  Future<void> switchCamera() async {
    final session = activeCall.value;
    if (session == null || !session.hasLocalVideo) return;
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (_) {}
  }

  bool _webRtcInitialized = false;

  /// WebRTC প্রথম ব্যবহারের আগেই অডিও সেটিং ঠিক করা হয়।
  ///
  /// Android-এ ফোনের নিজের (hardware) echo canceller ও noise suppressor
  /// ব্যবহার করা হয় — এগুলো ফোনের স্পিকার/মাইকের সঙ্গে মিলিয়ে তৈরি,
  /// লাউডস্পিকারেও প্রতিধ্বনি ভালো কাটে। সেই সঙ্গে communication
  /// audio configuration (MODE_IN_COMMUNICATION, voice-call stream)
  /// স্পষ্ট করে দেওয়া হয়, যাতে অডিও পথটা কলের মতোই থাকে।
  /// এই initialize আগে না ডাকলে প্লাগইন নিজে default দিয়ে চালু হয়ে
  /// যায়, তখন এই সেটিং আর বসে না।
  Future<void> _ensureWebRtcInitialized() async {
    if (_webRtcInitialized) return;
    _webRtcInitialized = true;
    try {
      await WebRTC.initialize(
        options: {
          'androidUseHardwareAudioProcessing': true,
          'androidAudioConfiguration': AndroidAudioConfiguration.communication
              .toMap(),
        },
      );
    } catch (_) {
      // ব্যর্থ হলেও প্লাগইনের default সেটিংয়ে কল চলবে।
    }
  }

  Future<void> _setupPeerConnection(CallSession session) async {
    await _ensureWebRtcInitialized();
    _remoteDescriptionSet = false;
    _pendingIce.clear();
    _seenSignalIds.clear();
    final pc = await createPeerConnection(await _fetchIceServers());
    _pc = pc;
    pc.onIceCandidate = (candidate) {
      unawaited(
        _sendSignal(session, 'ice', {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }).catchError((_) {}),
      );
    };
    // অন্য পক্ষের শব্দ/ভিডিও এলে পর্দায় দেখানোর জন্য রাখা হয়।
    pc.onTrack = (event) {
      if (activeCall.value != session || event.streams.isEmpty) return;
      session.update(() => session.remoteStream = event.streams.first);
    };
    pc.onConnectionState = (state) {
      if (activeCall.value != session) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        session.update(() {
          session.phase = CallPhase.inCall;
          session.connectedAt ??= DateTime.now();
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (session.phase != CallPhase.ended) {
          unawaited(
            _finish(
              endReason: L.s('সংযোগ বিচ্ছিন্ন হয়েছে'),
              updateStatus: 'ended',
            ),
          );
        }
      }
    };
    // স্পিকার কোথায় বাজবে তা getUserMedia-র আগেই ঠিক করা হয়।
    // প্লাগইনের default তালিকায় লাউডস্পিকার আগে থাকে, আর
    // getUserMedia-র ভেতরেই অডিও চালু হয়ে যায় — পরে বদলাতে গেলে
    // মাঝে মাঝে ভয়েস কলও লাউডস্পিকারে থেকে যেত, তাতে প্রতিধ্বনি
    // হতো। ভয়েস কলে কানের স্পিকার, ভিডিও কলে লাউডস্পিকার।
    try {
      await Helper.setSpeakerphoneOn(session.speakerOn);
    } catch (_) {}
    // প্রতিধ্বনি ও শব্দ-দমন ফোনের hardware দিয়েই হয় (ওপরে
    // _ensureWebRtcInitialized দেখুন), তাই WebRTC-র software
    // echo/noise processing এখানে বন্ধ রাখা হয়েছে। দুটো একসঙ্গে
    // চললে software-টা hardware-এর বদলে যাওয়া শব্দে ঠিকমতো
    // হিসাব মেলাতে পারে না, ফলে আওয়াজ ডাবল/প্রতিধ্বনি শোনা যায়।
    // শুধু স্বয়ংক্রিয় ভলিউম (AGC) ও highpass software-এ থাকে।
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'mandatory': {
          'googEchoCancellation': false,
          'googNoiseSuppression': false,
          'googAutoGainControl': true,
          'googHighpassFilter': true,
        },
        'optional': [
          {'echoCancellation': false},
          {'noiseSuppression': false},
          {'autoGainControl': true},
          {'googEchoCancellation2': false},
          {'googDAEchoCancellation': false},
          {'googTypingNoiseDetection': true},
        ],
      },
      // ভিডিও কলে সামনের ক্যামেরা, সর্বোচ্চ 720p (ডাটা বাঁচাতে)।
      // শুধু শব্দে ধরলে (cameraOn false) ভিডিও নেওয়া হয় না।
      'video': session.isVideo && session.cameraOn
          ? {
              'mandatory': {
                'minWidth': '640',
                'minHeight': '480',
                'maxWidth': '1280',
                'maxHeight': '720',
                'minFrameRate': '24',
                'maxFrameRate': '30',
              },
              'facingMode': 'user',
              'optional': [],
            }
          : false,
    });
    // অডিও চালু হওয়ার পর আরেকবার একই routing বসানো হয়, যাতে
    // চালু হওয়ার সময়ের default বাছাইটা থেকে না যায়।
    try {
      await Helper.setSpeakerphoneOn(session.speakerOn);
    } catch (_) {}
    for (final track in _localStream!.getTracks()) {
      await pc.addTrack(track, _localStream!);
    }
    session.update(() {
      session.localStream = _localStream;
      session.hasLocalVideo = _localStream!.getVideoTracks().isNotEmpty;
    });
    // অন্য পক্ষের সিগন্যাল Realtime-এ শোনা হয়।
    _signalsSub = _client
        .from('call_signals')
        .stream(primaryKey: ['id'])
        .eq('call_id', session.callId)
        .order('created_at', ascending: true)
        .listen((rows) {
          for (final row in rows) {
            if (row['from_user'] == _myId) continue;
            unawaited(_handleSignal(session, row));
          }
        });
  }

  Future<void> _handleSignal(
    CallSession session,
    Map<String, dynamic> row,
  ) async {
    if (activeCall.value != session || _pc == null) return;
    final signalId = row['id'] as String?;
    if (signalId != null && !_seenSignalIds.add(signalId)) return;
    final type = row['type'] as String?;
    final payload = Map<String, dynamic>.from(row['payload'] as Map);
    try {
      switch (type) {
        case 'offer':
          if (session.isCaller) return;
          await _pc!.setRemoteDescription(
            RTCSessionDescription(
              payload['sdp'] as String?,
              payload['type'] as String?,
            ),
          );
          _remoteDescriptionSet = true;
          await _flushPendingIce();
          final answer = await _pc!.createAnswer();
          await _pc!.setLocalDescription(answer);
          await _sendSignal(session, 'answer', {
            'sdp': answer.sdp,
            'type': answer.type,
          });
        case 'answer':
          if (!session.isCaller || _remoteDescriptionSet) return;
          await _pc!.setRemoteDescription(
            RTCSessionDescription(
              payload['sdp'] as String?,
              payload['type'] as String?,
            ),
          );
          _remoteDescriptionSet = true;
          await _flushPendingIce();
          session.update(() {
            if (session.phase == CallPhase.outgoingRinging) {
              session.phase = CallPhase.connecting;
            }
          });
        case 'ice':
          final candidate = RTCIceCandidate(
            payload['candidate'] as String?,
            payload['sdpMid'] as String?,
            (payload['sdpMLineIndex'] as num?)?.toInt(),
          );
          if (_remoteDescriptionSet) {
            await _pc!.addCandidate(candidate);
          } else {
            _pendingIce.add(candidate);
          }
      }
    } catch (_) {
      // একটা সিগন্যাল ব্যর্থ হলে বাকিগুলো চলবে।
    }
  }

  Future<void> _flushPendingIce() async {
    final pending = List<RTCIceCandidate>.from(_pendingIce);
    _pendingIce.clear();
    for (final candidate in pending) {
      try {
        await _pc?.addCandidate(candidate);
      } catch (_) {}
    }
  }

  Future<void> _sendSignal(
    CallSession session,
    String type,
    Map<String, dynamic> payload,
  ) {
    return _client.from('call_signals').insert({
      'call_id': session.callId,
      'from_user': _myId,
      'type': type,
      'payload': payload,
    });
  }

  /// অন্য পক্ষ কল কাটলে/ধরলে অবস্থা দেখে পর্দা বদলানো হয়।
  void _watchCallRow(CallSession session) {
    _callRowSub = _client
        .from('calls')
        .stream(primaryKey: ['id'])
        .eq('id', session.callId)
        .listen((rows) {
          if (rows.isEmpty || activeCall.value != session) return;
          final status = rows.first['status'] as String?;
          switch (status) {
            case 'accepted':
              _ringTimeout?.cancel();
              session.update(() {
                if (session.phase == CallPhase.outgoingRinging) {
                  session.phase = CallPhase.connecting;
                }
              });
            case 'rejected':
              unawaited(
                _finish(
                  endReason: session.isCaller
                      ? L.s('কল কেটে দেওয়া হয়েছে')
                      : L.s('কল শেষ হয়েছে'),
                  updateStatus: null,
                ),
              );
            case 'ended':
              unawaited(
                _finish(endReason: L.s('কল শেষ হয়েছে'), updateStatus: null),
              );
            case 'missed':
              unawaited(
                _finish(
                  endReason: session.isCaller
                      ? L.s('কেউ কল ধরেননি')
                      : L.s('মিসড কল'),
                  updateStatus: null,
                ),
              );
          }
        });
  }

  void _startRingTimeout(CallSession session) {
    _ringTimeout?.cancel();
    _ringTimeout = Timer(const Duration(seconds: 45), () {
      if (activeCall.value != session) return;
      if (session.phase == CallPhase.outgoingRinging ||
          session.phase == CallPhase.incomingRinging) {
        unawaited(
          _finish(
            endReason: session.isCaller ? L.s('কেউ কল ধরেননি') : L.s('মিসড কল'),
            updateStatus: 'missed',
          ),
        );
      }
    });
  }

  /// কল শেষ: অবস্থা সার্ভারে জানিয়ে সব যন্ত্রপাতি বন্ধ করা হয়।
  /// updateStatus null হলে সার্ভারে আর কিছু লেখা হয় না
  /// (অন্য পক্ষই শেষ করেছে)।
  Future<void> _finish({
    required String endReason,
    required String? updateStatus,
  }) async {
    final session = activeCall.value;
    if (session == null || session.phase == CallPhase.ended) return;
    _ringTimeout?.cancel();
    // কথা হয়ে থাকলে কতক্ষণ কথা হয়েছে তা শেষের লেখায় দেখানো হয়,
    // যেমন "কল শেষ হয়েছে • ২:৩৫"।
    final connectedAt = session.connectedAt;
    final talkedFor = connectedAt == null
        ? null
        : DateTime.now().difference(connectedAt);
    session.update(() {
      session.phase = CallPhase.ended;
      session.endReason = talkedFor == null
          ? endReason
          : '$endReason • ${formatDurationBengali(talkedFor)}';
    });
    if (updateStatus != null) {
      try {
        await _client
            .from('calls')
            .update({
              'status': updateStatus,
              'ended_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', session.callId);
      } catch (_) {}
    }
    await _cleanupMedia();
    // শেষের কারণটা একটু দেখিয়ে পর্দা বন্ধ করা হয় (main.dart শোনে)।
    // দৈর্ঘ্যসহ লেখা পড়তে একটু বেশি সময় দেওয়া হয়।
    Timer(Duration(milliseconds: talkedFor == null ? 1600 : 2600), () {
      if (activeCall.value == session) {
        activeCall.value = null;
      }
    });
  }

  Future<void> _cleanupMedia() async {
    await _signalsSub?.cancel();
    _signalsSub = null;
    await _callRowSub?.cancel();
    _callRowSub = null;
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {}
    for (final track in _localStream?.getTracks() ?? []) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;
    final session = activeCall.value;
    if (session != null) {
      session.update(() {
        session.localStream = null;
        session.remoteStream = null;
        session.hasLocalVideo = false;
      });
    }
    try {
      await _pc?.close();
    } catch (_) {}
    try {
      await _pc?.dispose();
    } catch (_) {}
    _pc = null;
    _remoteDescriptionSet = false;
    _pendingIce.clear();
    _seenSignalIds.clear();
  }
}
