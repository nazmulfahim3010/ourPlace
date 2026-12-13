/// Lifecycle states for an E2EE WebRTC voice or video call.
enum CallState {
  idle,
  outgoingRinging,
  incomingRinging,
  connecting,
  connected,
  ended,
}

/// Immutable state snapshot of an active or ringing peer-to-peer call.
class CallSession {
  final String callId;
  final String callerUsername;
  final String calleeUsername;
  final bool isVideo;
  final CallState state;
  final DateTime startedAt;
  final DateTime? connectedAt;
  final bool isMuted;
  final bool isSpeakerOn;
  final bool isCameraEnabled;
  final String? endReason;

  const CallSession({
    required this.callId,
    required this.callerUsername,
    required this.calleeUsername,
    required this.isVideo,
    required this.state,
    required this.startedAt,
    this.connectedAt,
    this.isMuted = false,
    this.isSpeakerOn = false,
    this.isCameraEnabled = true,
    this.endReason,
  });

  bool get isActive =>
      state == CallState.outgoingRinging ||
      state == CallState.incomingRinging ||
      state == CallState.connecting ||
      state == CallState.connected;

  CallSession copyWith({
    CallState? state,
    DateTime? connectedAt,
    bool? isMuted,
    bool? isSpeakerOn,
    bool? isCameraEnabled,
    String? endReason,
  }) {
    return CallSession(
      callId: callId,
      callerUsername: callerUsername,
      calleeUsername: calleeUsername,
      isVideo: isVideo,
      state: state ?? this.state,
      startedAt: startedAt,
      connectedAt: connectedAt ?? this.connectedAt,
      isMuted: isMuted ?? this.isMuted,
      isSpeakerOn: isSpeakerOn ?? this.isSpeakerOn,
      isCameraEnabled: isCameraEnabled ?? this.isCameraEnabled,
      endReason: endReason ?? this.endReason,
    );
  }
}
