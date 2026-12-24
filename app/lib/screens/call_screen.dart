import 'dart:async';

import '../language_service.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../calls/call_service.dart';
import '../time_format.dart';
import '../widgets/user_avatar.dart';

/// কলের পর্দা: কল করা, ইনকামিং কল, আর কথা চলার সময় একই পর্দা
/// অবস্থা অনুযায়ী বদলায়। ভিডিও কলে অন্য পক্ষের ভিডিও পুরো পর্দায়,
/// নিজেরটা ছোট করে কোণায়। কল শেষ হলে main.dart পর্দা বন্ধ করে দেয়।
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.session});

  final CallSession session;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _ticker;
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  bool _renderersReady = false;
  MediaStream? _localShown;
  MediaStream? _remoteShown;

  @override
  void initState() {
    super.initState();
    // কথা চলার সময় প্রতি সেকেন্ডে টাইমার হালনাগাদ করা হয়।
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.session.phase == CallPhase.inCall) {
        setState(() {});
      }
    });
    if (widget.session.isVideo) {
      unawaited(_initRenderers());
    }
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    if (!mounted) return;
    setState(() => _renderersReady = true);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_localRenderer.dispose());
    unawaited(_remoteRenderer.dispose());
    super.dispose();
  }

  /// session-এর stream বদলালে renderer-এ বসানো হয়।
  void _syncRenderers(CallSession session) {
    if (!_renderersReady) return;
    if (_localShown != session.localStream) {
      _localShown = session.localStream;
      _localRenderer.srcObject = session.localStream;
    }
    if (_remoteShown != session.remoteStream) {
      _remoteShown = session.remoteStream;
      _remoteRenderer.srcObject = session.remoteStream;
    }
  }

  bool get _remoteHasVideo =>
      widget.session.remoteStream?.getVideoTracks().isNotEmpty ?? false;

  String get _statusText {
    final session = widget.session;
    return switch (session.phase) {
      CallPhase.outgoingRinging =>
        session.isVideo ? L.s('ভিডিও কল করা হচ্ছে...') : L.s('কল করা হচ্ছে...'),
      CallPhase.incomingRinging =>
        session.isVideo ? L.s('ভিডিও কল আসছে') : L.s('ভয়েস কল আসছে'),
      CallPhase.connecting => L.s('সংযোগ হচ্ছে...'),
      CallPhase.inCall => _elapsedText,
      CallPhase.ended => session.endReason ?? L.s('কল শেষ হয়েছে'),
    };
  }

  String get _elapsedText {
    final connectedAt = widget.session.connectedAt;
    if (connectedAt == null) return L.s('কথা চলছে');
    final elapsed = DateTime.now().difference(connectedAt);
    final minutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds % 60;
    return '${bengaliDigits(minutes.toString().padLeft(2, '0'))}:'
        '${bengaliDigits(seconds.toString().padLeft(2, '0'))}';
  }

  Future<void> _accept() async {
    try {
      await CallService.instance.acceptCall();
    } on CallException catch (e) {
      if (!mounted) return;
      if (e.cameraDenied) {
        // ক্যামেরা অনুমতি নেই — শুধু শব্দে ধরার প্রস্তাব।
        final voiceOnly = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(L.s('ক্যামেরার অনুমতি নেই')),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(L.s('কেটে দিন')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(L.s('শুধু শব্দে ধরুন')),
              ),
            ],
          ),
        );
        if (voiceOnly == true) {
          try {
            await CallService.instance.acceptCall(voiceOnly: true);
          } on CallException catch (e2) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(e2.message)));
            }
          }
        } else {
          await CallService.instance.rejectCall();
        }
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final session = widget.session;
        _syncRenderers(session);
        // ভিডিও পর্দা: কল করা/সংযোগ/কথা চলার সময়। ইনকামিং ও শেষে
        // সাধারণ পর্দা (নাম-ছবি) দেখানো হয়।
        final showVideo =
            session.isVideo &&
            session.phase != CallPhase.incomingRinging &&
            session.phase != CallPhase.ended;
        return showVideo
            ? _buildVideo(context, session)
            : _buildPlain(context, session);
      },
    );
  }

  Widget _buildVideo(BuildContext context, CallSession session) {
    final theme = Theme.of(context);
    final inCall =
        session.phase == CallPhase.inCall ||
        session.phase == CallPhase.connecting;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // অন্য পক্ষের ভিডিও পুরো পর্দায়; না এলে নিজেরটা/ছবি।
          if (_renderersReady && _remoteHasVideo)
            RTCVideoView(
              _remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else if (_renderersReady && session.hasLocalVideo)
            RTCVideoView(
              _localRenderer,
              mirror: true,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else
            Center(
              child: UserAvatar(
                displayName: session.otherName,
                avatarUrl: session.otherAvatarUrl,
                radius: 56,
              ),
            ),
          // নিজের ছোট ভিডিও কোণায় (অন্য পক্ষেরটা চললে)।
          if (_renderersReady && _remoteHasVideo && session.hasLocalVideo)
            Positioned(
              top: 48,
              right: 16,
              width: 104,
              height: 148,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: session.cameraOn
                    ? RTCVideoView(
                        _localRenderer,
                        mirror: true,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : Container(
                        color: Colors.grey.shade900,
                        child: const Icon(
                          Icons.videocam_off,
                          color: Colors.white70,
                        ),
                      ),
              ),
            ),
          // নাম ও অবস্থা/টাইমার ওপরে।
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                child: Column(
                  children: [
                    Text(
                      session.otherName,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _statusText,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white70,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
          // নিয়ন্ত্রণ নিচে।
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallActionButton(
                      icon: session.muted ? Icons.mic_off : Icons.mic,
                      label: session.muted
                          ? L.s('শব্দ চালু')
                          : L.s('শব্দ বন্ধ'),
                      background: session.muted
                          ? theme.colorScheme.primaryContainer
                          : Colors.white24,
                      foreground: Colors.white,
                      labelColor: Colors.white,
                      onPressed: inCall
                          ? CallService.instance.toggleMute
                          : null,
                    ),
                    _CallActionButton(
                      icon: session.cameraOn
                          ? Icons.videocam
                          : Icons.videocam_off,
                      label: session.cameraOn
                          ? L.s('ক্যামেরা বন্ধ')
                          : L.s('ক্যামেরা চালু'),
                      background: session.cameraOn
                          ? Colors.white24
                          : theme.colorScheme.primaryContainer,
                      foreground: Colors.white,
                      labelColor: Colors.white,
                      onPressed: session.hasLocalVideo
                          ? CallService.instance.toggleCamera
                          : null,
                    ),
                    _CallActionButton(
                      icon: Icons.call_end,
                      label: session.phase == CallPhase.outgoingRinging
                          ? L.s('বাতিল')
                          : L.s('কল শেষ'),
                      background: theme.colorScheme.error,
                      foreground: theme.colorScheme.onError,
                      labelColor: Colors.white,
                      onPressed: () => CallService.instance.endCall(),
                    ),
                    _CallActionButton(
                      icon: Icons.cameraswitch_outlined,
                      label: L.s('ক্যামেরা বদল'),
                      background: Colors.white24,
                      foreground: Colors.white,
                      labelColor: Colors.white,
                      onPressed: session.hasLocalVideo && session.cameraOn
                          ? () => CallService.instance.switchCamera()
                          : null,
                    ),
                    _CallActionButton(
                      icon: session.speakerOn
                          ? Icons.volume_up
                          : Icons.volume_down_outlined,
                      label: L.s('স্পিকার'),
                      background: session.speakerOn
                          ? theme.colorScheme.primaryContainer
                          : Colors.white24,
                      foreground: Colors.white,
                      labelColor: Colors.white,
                      onPressed: inCall
                          ? () => CallService.instance.toggleSpeaker()
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlain(BuildContext context, CallSession session) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            children: [
              const Spacer(),
              UserAvatar(
                displayName: session.otherName,
                avatarUrl: session.otherAvatarUrl,
                radius: 56,
              ),
              const SizedBox(height: 24),
              Text(
                session.otherName,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _statusText,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const Spacer(),
              if (session.phase == CallPhase.incomingRinging)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallActionButton(
                      icon: Icons.call_end,
                      label: L.s('কেটে দিন'),
                      background: theme.colorScheme.error,
                      foreground: theme.colorScheme.onError,
                      onPressed: () => CallService.instance.rejectCall(),
                    ),
                    _CallActionButton(
                      icon: session.isVideo ? Icons.videocam : Icons.call,
                      label: L.s('ধরুন'),
                      background: Colors.green.shade700,
                      foreground: Colors.white,
                      onPressed: _accept,
                    ),
                  ],
                )
              else if (session.phase != CallPhase.ended)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallActionButton(
                      icon: session.muted ? Icons.mic_off : Icons.mic,
                      label: session.muted
                          ? L.s('শব্দ চালু')
                          : L.s('শব্দ বন্ধ'),
                      background: session.muted
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      foreground: theme.colorScheme.onSurface,
                      onPressed:
                          session.phase == CallPhase.inCall ||
                              session.phase == CallPhase.connecting
                          ? CallService.instance.toggleMute
                          : null,
                    ),
                    _CallActionButton(
                      icon: Icons.call_end,
                      label: session.phase == CallPhase.outgoingRinging
                          ? L.s('বাতিল')
                          : L.s('কল শেষ'),
                      background: theme.colorScheme.error,
                      foreground: theme.colorScheme.onError,
                      onPressed: () => CallService.instance.endCall(),
                    ),
                    _CallActionButton(
                      icon: session.speakerOn
                          ? Icons.volume_up
                          : Icons.volume_down_outlined,
                      label: L.s('স্পিকার'),
                      background: session.speakerOn
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      foreground: theme.colorScheme.onSurface,
                      onPressed:
                          session.phase == CallPhase.inCall ||
                              session.phase == CallPhase.connecting
                          ? () => CallService.instance.toggleSpeaker()
                          : null,
                    ),
                  ],
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.labelColor,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? labelColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          onPressed: onPressed,
          icon: Icon(icon, size: 28),
          style: IconButton.styleFrom(
            backgroundColor: background,
            foregroundColor: foreground,
            disabledBackgroundColor: background.withValues(alpha: 0.4),
            padding: const EdgeInsets.all(18),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: labelColor),
        ),
      ],
    );
  }
}
