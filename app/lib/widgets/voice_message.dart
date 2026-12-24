import 'dart:async';
import 'dart:math' as math;

import '../language_service.dart';
import '../media_cache.dart';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

import '../time_format.dart';

/// একসঙ্গে একটাই ভয়েস বাজবে: নতুনটা চালালে আগেরটা থেমে যায়।
Future<void> Function()? _stopActivePlayback;

/// waveform-এর বার সংখ্যা (সব ভয়েসে একই)।
const int waveformBarCount = 36;

/// রেকর্ডের amplitude নমুনা (dBFS, সাধারণত -60..0) থেকে
/// ০-১০০ মানের বার বানানো হয়। নমুনা বেশি হলে গড় করে
/// [waveformBarCount]-এ নামানো হয়, কম হলে ছড়িয়ে দেওয়া হয়।
List<int> waveformBarsFromAmplitudes(List<double> amplitudesDb) {
  if (amplitudesDb.isEmpty) return List.filled(waveformBarCount, 12);
  double normalize(double db) {
    // -50dB-এর নিচে প্রায় নীরব, 0dB সবচেয়ে জোরে।
    final v = ((db + 50) / 50).clamp(0.0, 1.0);
    return 8 + v * 92;
  }

  final bars = <int>[];
  for (var i = 0; i < waveformBarCount; i++) {
    final start = (i * amplitudesDb.length / waveformBarCount).floor();
    var end = ((i + 1) * amplitudesDb.length / waveformBarCount).ceil();
    if (end <= start) end = start + 1;
    if (end > amplitudesDb.length) end = amplitudesDb.length;
    var peak = -100.0;
    for (var j = start; j < end; j++) {
      peak = math.max(peak, amplitudesDb[j]);
    }
    bars.add(normalize(peak).round().clamp(4, 100));
  }
  return bars;
}

/// সার্ভারে পাঠানোর রূপ: "12,40,88,..."।
String encodeWaveform(List<int> bars) => bars.join(',');

/// সার্ভার থেকে আসা রূপ পড়া; পুরনো মেসেজে (null/ভুল) সমান বার।
List<int> decodeWaveform(String? encoded) {
  if (encoded == null || encoded.isEmpty) {
    return List.filled(waveformBarCount, 30);
  }
  final values = <int>[];
  for (final part in encoded.split(',')) {
    final v = int.tryParse(part.trim());
    if (v != null) values.add(v.clamp(4, 100));
  }
  if (values.isEmpty) return List.filled(waveformBarCount, 30);
  if (values.length == waveformBarCount) return values;
  // সংখ্যা না মিললে ছড়িয়ে/কমিয়ে ঠিক করা হয়।
  return [
    for (var i = 0; i < waveformBarCount; i++)
      values[(i * values.length / waveformBarCount).floor()
          .clamp(0, values.length - 1)],
  ];
}

/// ঢেউ ঢেউ বার: বাজানো অংশের রঙ আলাদা (progress ০-১)।
class WaveformBars extends StatelessWidget {
  const WaveformBars({
    super.key,
    required this.bars,
    this.progress = 0,
    this.height = 32,
  });

  final List<int> bars;
  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final playedCount = (bars.length * progress.clamp(0.0, 1.0)).round();
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < bars.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: Container(
                height: math.max(3, height * bars[i] / 100),
                decoration: BoxDecoration(
                  color: i < playedCount
                      ? colors.primary
                      : colors.onSurfaceVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// ভয়েস মেসেজের বুদবুদ: চালানো/থামানো বাটন, ঢেউ বার আর সময়।
/// ফাইল একবার নামলে ক্যাশ থেকে বাজে (MediaCache)।
class VoiceMessageBubble extends StatefulWidget {
  const VoiceMessageBubble({
    super.key,
    required this.audioPath,
    this.durationMs,
    this.waveform,
    this.decrypt,
  });

  /// এনক্রিপ্টেড ভয়েস হলে ciphertext খোলার কাজ (v1.21.0)।
  final Future<List<int>?> Function(List<int> bytes)? decrypt;

  /// voice-messages বাকেটে অডিওর পথ।
  final String audioPath;

  /// রেকর্ডিংয়ের দৈর্ঘ্য (মিলিসেকেন্ড), জানা থাকলে।
  final int? durationMs;

  /// রেকর্ডের সময়ের ঢেউ (encodeWaveform রূপে), থাকলে।
  final String? waveform;

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  final _player = AudioPlayer();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;

  bool _playing = false;
  bool _loading = false;
  bool _started = false;
  bool _error = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    if (widget.durationMs != null && widget.durationMs! > 0) {
      _duration = Duration(milliseconds: widget.durationMs!);
    }
    _positionSub = _player.onPositionChanged.listen((position) {
      if (mounted) setState(() => _position = position);
    });
    _durationSub = _player.onDurationChanged.listen((duration) {
      if (mounted && duration > Duration.zero) {
        setState(() => _duration = duration);
      }
    });
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _started = false;
          _position = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completeSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _stopFromOther() async {
    try {
      await _player.pause();
    } catch (_) {}
    if (mounted) setState(() => _playing = false);
  }

  Future<void> _toggle() async {
    if (_loading) return;
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    // অন্য কোনো ভয়েস বাজলে সেটা থামিয়ে দেওয়া হয়।
    final stopOther = _stopActivePlayback;
    if (stopOther != null && stopOther != _stopFromOther) {
      await stopOther();
    }
    _stopActivePlayback = _stopFromOther;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      if (_started) {
        await _player.resume();
      } else {
        // ক্যাশে থাকলে লোকাল ফাইল, না থাকলে একবার ডাউনলোড।
        final file = await MediaCache.fileFor(
          'voice-messages',
          widget.audioPath,
          decrypt: widget.decrypt,
        );
        await _player.play(DeviceFileSource(file.path));
        _started = true;
      }
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
          _started = false;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final totalMs = _duration.inMilliseconds;
    final progress = totalMs > 0
        ? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;
    final shown = _playing || _position > Duration.zero ? _position : _duration;
    return SizedBox(
      width: 220,
      child: Row(
        children: [
          IconButton.filled(
            onPressed: _toggle,
            icon: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(_playing ? Icons.pause : Icons.play_arrow),
            tooltip: _playing ? L.s('থামান') : L.s('শুনুন'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                WaveformBars(
                  bars: decodeWaveform(widget.waveform),
                  progress: progress,
                ),
                const SizedBox(height: 4),
                Text(
                  _error
                      ? L.s('শোনা যায়নি, আবার চাপ দিন')
                      : '🎤 ${formatDurationBengali(shown)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _error ? colors.error : colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
