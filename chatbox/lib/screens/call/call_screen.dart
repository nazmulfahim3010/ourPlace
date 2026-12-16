import 'dart:async';
import 'package:chatbox/core/theme/app_theme.dart';
import 'package:chatbox/models/call_session.dart';
import 'package:chatbox/services/call_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Minimalist dark-mode E2EE Voice & Video Call screen.
class CallScreen extends StatefulWidget {
  final CallService callService;
  final String partnerName;
  final String currentUsername;

  const CallScreen({
    super.key,
    required this.callService,
    required this.partnerName,
    required this.currentUsername,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  StreamSubscription<CallSession?>? _sub;
  CallSession? _session;
  Timer? _clockTimer;
  Duration _elapsed = Duration.zero;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _session = widget.callService.currentSession;
    _syncClock(_session);
    _sub = widget.callService.sessionStream.listen((next) {
      if (!mounted) return;
      setState(() => _session = next);
      _syncClock(next);
      if (next?.state == CallState.ended && !_popped) {
        _popped = true;
        Future.delayed(const Duration(milliseconds: 900), () {
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        });
      }
    });
  }

  void _syncClock(CallSession? s) {
    if (s?.state == CallState.connected && _clockTimer == null) {
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _session?.connectedAt == null) return;
        setState(() {
          _elapsed = DateTime.now().difference(_session!.connectedAt!);
        });
      });
    } else if (s?.state != CallState.connected) {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  String _statusText(CallSession? s) {
    if (s == null) return 'Calling...';
    switch (s.state) {
      case CallState.idle:
        return 'Preparing...';
      case CallState.outgoingRinging:
        return 'Ringing...';
      case CallState.incomingRinging:
        return s.isVideo ? 'Incoming encrypted video call' : 'Incoming encrypted voice call';
      case CallState.connecting:
        return 'Connecting...';
      case CallState.connected:
        return _formatDuration(_elapsed);
      case CallState.ended:
        return s.endReason ?? 'Call ended';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    final isVideo = s?.isVideo ?? false;
    final isIncoming = s?.state == CallState.incomingRinging;
    final clean = widget.partnerName.replaceFirst(RegExp(r'^@+'), '').trim();
    final initial = clean.isNotEmpty ? clean[0].toUpperCase() : '?';

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Remote video or voice avatar center
            if (isVideo && s?.state == CallState.connected)
              Positioned.fill(
                child: RTCVideoView(
                  widget.callService.remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              )
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: AppTheme.surfaceCharcoal,
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      widget.partnerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, color: AppTheme.rose, size: 14),
                        const SizedBox(width: 6),
                        Text(
                          _statusText(s),
                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Local PiP preview for video calls (only once localRenderer is initialized)
            if (isVideo &&
                (s?.isCameraEnabled ?? true) &&
                (s?.state == CallState.outgoingRinging ||
                    s?.state == CallState.connecting ||
                    s?.state == CallState.connected))
              Positioned(
                top: 16,
                right: 16,
                width: 110,
                height: 156,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    color: AppTheme.surfaceCharcoal,
                    child: RTCVideoView(
                      widget.callService.localRenderer,
                      mirror: true,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
              ),

            // Bottom call controls
            Positioned(
              left: 24,
              right: 24,
              bottom: 32,
              child: isIncoming
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CallActionButton(
                          icon: Icons.call_end,
                          label: 'Decline',
                          background: const Color(0xFFD32F2F),
                          onTap: () => widget.callService.rejectCall(),
                        ),
                        _CallActionButton(
                          icon: isVideo ? Icons.videocam : Icons.call,
                          label: 'Accept',
                          background: const Color(0xFF2E7D32),
                          onTap: () => widget.callService.acceptCall(),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CallActionButton(
                          icon: (s?.isMuted ?? false) ? Icons.mic_off : Icons.mic,
                          label: (s?.isMuted ?? false) ? 'Unmute' : 'Mute',
                          background: (s?.isMuted ?? false)
                              ? Colors.white24
                              : AppTheme.surfaceCharcoal,
                          onTap: () => widget.callService.toggleMute(),
                        ),
                        _CallActionButton(
                          icon: (s?.isSpeakerOn ?? false)
                              ? Icons.volume_up
                              : Icons.hearing,
                          label: 'Speaker',
                          background: (s?.isSpeakerOn ?? false)
                              ? Colors.white24
                              : AppTheme.surfaceCharcoal,
                          onTap: () => widget.callService.toggleSpeaker(),
                        ),
                        if (isVideo)
                          _CallActionButton(
                            icon: Icons.cameraswitch_outlined,
                            label: 'Flip',
                            background: AppTheme.surfaceCharcoal,
                            onTap: () => widget.callService.switchCamera(),
                          ),
                        _CallActionButton(
                          icon: Icons.call_end,
                          label: 'End',
                          background: const Color(0xFFD32F2F),
                          onTap: () => widget.callService.endCall(),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color background;
  final VoidCallback onTap;

  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(32),
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
