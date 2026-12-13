import 'dart:async';
import 'dart:convert';
import 'package:chatbox/core/utils/hash_utils.dart';
import 'package:chatbox/core/utils/id_utils.dart';
import 'package:chatbox/models/call_session.dart';
import 'package:chatbox/models/ephemeral_relay_envelope.dart';
import 'package:chatbox/services/chat_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Contract for peer-to-peer E2EE WebRTC voice and video calls.
abstract class CallService {
  CallSession? get currentSession;
  Stream<CallSession?> get sessionStream;
  RTCVideoRenderer get localRenderer;
  RTCVideoRenderer get remoteRenderer;

  Future<CallSession> startCall({
    required String currentUserId,
    required String partnerId,
    required bool isVideo,
  });

  Future<void> acceptCall();
  Future<void> rejectCall();
  Future<void> endCall({String reason = 'Ended'});
  Future<void> toggleMute();
  Future<void> toggleSpeaker();
  Future<void> toggleCamera();
  Future<void> switchCamera();
  Future<void> handleInboundCallEnvelope(EphemeralRelayEnvelope envelope);
  Future<void> dispose();
}

/// WebRTC implementation whose SDP/ICE signaling travels exclusively over
/// Nest's sealed-sender inbox ([ChatService.sendEphemeralEnvelope]).
class WebRtcCallService implements CallService {
  final ChatService _chatService;

  CallSession? _session;
  final StreamController<CallSession?> _sessionController =
      StreamController<CallSession?>.broadcast();

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  String? _pendingOfferSdp;
  final List<RTCIceCandidate> _pendingRemoteIce = [];
  String? _localUserId;
  String? _remoteUserId;
  Timer? _ringTimeout;

  static const Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  WebRtcCallService({ChatService? chatService})
      : _chatService = chatService ?? ChatService();

  @override
  CallSession? get currentSession => _session;

  @override
  Stream<CallSession?> get sessionStream => _sessionController.stream;

  @override
  RTCVideoRenderer get localRenderer => _localRenderer;

  @override
  RTCVideoRenderer get remoteRenderer => _remoteRenderer;

  void _emit(CallSession? next) {
    _session = next;
    if (!_sessionController.isClosed) {
      _sessionController.add(next);
    }
  }

  Future<void> _ensureRenderers() async {
    if (_renderersInitialized) return;
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  Future<RTCPeerConnection> _createPeerConnection({
    required String callId,
    required String senderId,
    required String recipientId,
    required bool isVideo,
  }) async {
    await _ensureRenderers();
    final pc = await createPeerConnection(_iceConfig);

    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': isVideo
          ? {
              'facingMode': 'user',
              'width': {'ideal': 720},
              'height': {'ideal': 1280},
            }
          : false,
    });
    _localStream = stream;
    _localRenderer.srcObject = stream;
    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      _chatService
          .sendEphemeralEnvelope(
            EphemeralRelayEnvelope.callIce(
              callId: callId,
              senderId: senderId,
              recipientId: recipientId,
              candidate: candidate.candidate!,
              sdpMid: candidate.sdpMid,
              sdpMLineIndex: candidate.sdpMLineIndex,
            ),
          )
          .catchError((Object e) {
        debugPrint('CallService: ICE send failed: $e');
      });
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteRenderer.srcObject = event.streams.first;
      }
    };

    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        final active = _session;
        if (active != null && active.callId == callId) {
          _emit(active.copyWith(
            state: CallState.connected,
            connectedAt: active.connectedAt ?? DateTime.now(),
          ));
        }
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (_session?.callId == callId &&
            _session?.state != CallState.ended) {
          endCall(reason: 'Connection lost');
        }
      }
    };

    return pc;
  }

  @override
  Future<CallSession> startCall({
    required String currentUserId,
    required String partnerId,
    required bool isVideo,
  }) async {
    if (_session != null && _session!.isActive) {
      await endCall(reason: 'Replaced');
    }

    final normCaller = HashUtils.normalizeUsername(currentUserId);
    final normCallee = HashUtils.normalizeUsername(partnerId);
    final callId = IdUtils.newId('call');
    _localUserId = normCaller;
    _remoteUserId = normCallee;

    final session = CallSession(
      callId: callId,
      callerUsername: normCaller,
      calleeUsername: normCallee,
      isVideo: isVideo,
      state: CallState.outgoingRinging,
      startedAt: DateTime.now(),
      isSpeakerOn: isVideo,
      isCameraEnabled: isVideo,
    );
    _emit(session);

    try {
      final pc = await _createPeerConnection(
        callId: callId,
        senderId: normCaller,
        recipientId: normCallee,
        isVideo: isVideo,
      );
      _pc = pc;
      if (!isVideo) {
        await Helper.setSpeakerphoneOn(false);
      } else {
        await Helper.setSpeakerphoneOn(true);
      }

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      await _chatService.sendEphemeralEnvelope(
        EphemeralRelayEnvelope.callOffer(
          callId: callId,
          senderId: normCaller,
          recipientId: normCallee,
          sdp: offer.sdp ?? '',
          isVideo: isVideo,
        ),
      );
      _ringTimeout?.cancel();
      _ringTimeout = Timer(const Duration(seconds: 45), () {
        if (_session?.callId == callId &&
            _session?.state == CallState.outgoingRinging) {
          endCall(reason: 'No answer');
        }
      });
      return session;
    } catch (e) {
      await _cleanupMedia();
      _emit(session.copyWith(state: CallState.ended, endReason: 'Call failed'));
      rethrow;
    }
  }

  @override
  Future<void> acceptCall() async {
    final session = _session;
    final offerSdp = _pendingOfferSdp;
    final me = _localUserId;
    final peer = _remoteUserId;
    if (session == null ||
        offerSdp == null ||
        me == null ||
        peer == null ||
        session.state != CallState.incomingRinging) {
      return;
    }

    _emit(session.copyWith(state: CallState.connecting));

    try {
      final pc = await _createPeerConnection(
        callId: session.callId,
        senderId: me,
        recipientId: peer,
        isVideo: session.isVideo,
      );
      _pc = pc;
      await Helper.setSpeakerphoneOn(session.isVideo);

      await pc.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
      for (final ice in _pendingRemoteIce) {
        await pc.addCandidate(ice);
      }
      _pendingRemoteIce.clear();

      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);

      await _chatService.sendEphemeralEnvelope(
        EphemeralRelayEnvelope.callAnswer(
          callId: session.callId,
          senderId: me,
          recipientId: peer,
          sdp: answer.sdp ?? '',
        ),
      );
    } catch (e) {
      await endCall(reason: 'Could not connect');
      rethrow;
    }
  }

  @override
  Future<void> rejectCall() async {
    final session = _session;
    final me = _localUserId;
    final peer = _remoteUserId;
    if (session != null && me != null && peer != null) {
      try {
        await _chatService.sendEphemeralEnvelope(
          EphemeralRelayEnvelope.callReject(
            callId: session.callId,
            senderId: me,
            recipientId: peer,
          ),
        );
      } catch (_) {}
    }
    await _cleanupMedia();
    if (session != null) {
      _emit(session.copyWith(state: CallState.ended, endReason: 'Declined'));
    }
  }

  @override
  Future<void> endCall({String reason = 'Ended'}) async {
    final session = _session;
    final me = _localUserId;
    final peer = _remoteUserId;
    if (session != null &&
        session.state != CallState.ended &&
        me != null &&
        peer != null) {
      try {
        await _chatService.sendEphemeralEnvelope(
          EphemeralRelayEnvelope.callHangup(
            callId: session.callId,
            senderId: me,
            recipientId: peer,
          ),
        );
      } catch (_) {}
    }
    await _cleanupMedia();
    if (session != null && session.state != CallState.ended) {
      _emit(session.copyWith(state: CallState.ended, endReason: reason));
    }
  }

  @override
  Future<void> toggleMute() async {
    final session = _session;
    if (session == null) return;
    final nextMuted = !session.isMuted;
    for (final track in _localStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !nextMuted;
    }
    _emit(session.copyWith(isMuted: nextMuted));
  }

  @override
  Future<void> toggleSpeaker() async {
    final session = _session;
    if (session == null) return;
    final nextSpeaker = !session.isSpeakerOn;
    await Helper.setSpeakerphoneOn(nextSpeaker);
    _emit(session.copyWith(isSpeakerOn: nextSpeaker));
  }

  @override
  Future<void> toggleCamera() async {
    final session = _session;
    if (session == null || !session.isVideo) return;
    final nextCam = !session.isCameraEnabled;
    for (final track in _localStream?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = nextCam;
    }
    _emit(session.copyWith(isCameraEnabled: nextCam));
  }

  @override
  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    await Helper.switchCamera(tracks.first);
  }

  @override
  Future<void> handleInboundCallEnvelope(EphemeralRelayEnvelope envelope) async {
    if (!envelope.isCallSignal) return;
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(envelope.ciphertextPayload) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final callId = data['callId'] as String? ?? '';
    if (callId.isEmpty) return;

    switch (envelope.envelopeType) {
      case 'call_offer':
        // Ignore stale offers or if already in a different active call
        if (_session != null && _session!.isActive && _session!.callId != callId) {
          return;
        }
        final isVideo = data['isVideo'] as bool? ?? false;
        final sdp = data['sdp'] as String? ?? '';
        if (sdp.isEmpty) return;
        _pendingOfferSdp = sdp;
        _pendingRemoteIce.clear();
        _localUserId = HashUtils.normalizeUsername(envelope.recipientId);
        _remoteUserId = HashUtils.normalizeUsername(envelope.senderId);
        _emit(
          CallSession(
            callId: callId,
            callerUsername: _remoteUserId!,
            calleeUsername: _localUserId!,
            isVideo: isVideo,
            state: CallState.incomingRinging,
            startedAt: DateTime.now(),
            isSpeakerOn: isVideo,
            isCameraEnabled: isVideo,
          ),
        );
        break;

      case 'call_answer':
        final active = _session;
        if (active == null || active.callId != callId || _pc == null) return;
        final sdp = data['sdp'] as String? ?? '';
        if (sdp.isEmpty) return;
        _emit(active.copyWith(state: CallState.connecting));
        await _pc!.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        for (final ice in _pendingRemoteIce) {
          await _pc!.addCandidate(ice);
        }
        _pendingRemoteIce.clear();
        break;

      case 'call_ice':
        final candidate = data['candidate'] as String? ?? '';
        if (candidate.isEmpty) return;
        final ice = RTCIceCandidate(
          candidate,
          data['sdpMid'] as String?,
          data['sdpMLineIndex'] as int?,
        );
        if (_pc != null && _session?.callId == callId) {
          await _pc!.addCandidate(ice);
        } else {
          _pendingRemoteIce.add(ice);
        }
        break;

      case 'call_hangup':
      case 'call_reject':
        final active = _session;
        if (active == null || active.callId != callId) return;
        await _cleanupMedia();
        _emit(
          active.copyWith(
            state: CallState.ended,
            endReason: envelope.envelopeType == 'call_reject'
                ? 'Declined'
                : 'Ended by partner',
          ),
        );
        break;
    }
  }

  Future<void> _cleanupMedia() async {
    _ringTimeout?.cancel();
    _ringTimeout = null;
    _pendingOfferSdp = null;
    _pendingRemoteIce.clear();
    try {
      for (final track in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;

    if (_renderersInitialized) {
      _localRenderer.srcObject = null;
      _remoteRenderer.srcObject = null;
    }
  }

  @override
  Future<void> dispose() async {
    await _cleanupMedia();
    if (_renderersInitialized) {
      await _localRenderer.dispose();
      await _remoteRenderer.dispose();
      _renderersInitialized = false;
    }
    await _sessionController.close();
  }
}
