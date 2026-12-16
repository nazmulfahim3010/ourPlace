import 'dart:async';
import 'dart:convert';
import 'package:chatbox/core/utils/hash_utils.dart';
import 'package:chatbox/core/utils/id_utils.dart';
import 'package:chatbox/models/ephemeral_relay_envelope.dart';
import 'package:chatbox/models/screenshot_permission.dart';
import 'package:chatbox/services/chat_service.dart';
import 'package:chatbox/services/screen_security_service.dart';

/// Manages per-partner screenshot & screen-record permissions and alerts.
class ScreenshotPermissionService {
  final ChatService _chatService;
  final Map<String, ScreenshotGrant> _grants = {};
  final Map<String, Timer> _expiryTimers = {};
  final StreamController<ScreenshotGrant?> _grantController =
      StreamController<ScreenshotGrant?>.broadcast();
  final StreamController<ScreenshotAccessRequest> _requestController =
      StreamController<ScreenshotAccessRequest>.broadcast();

  String? _activeChatPartner;

  ScreenshotPermissionService({ChatService? chatService})
      : _chatService = chatService ?? ChatService();

  String _key(String username) => HashUtils.normalizeUsername(username);

  ScreenshotGrant? getGrant(String partnerUsername) {
    final k = _key(partnerUsername);
    final grant = _grants[k];
    if (grant == null) return null;
    if (!grant.isActive()) {
      _grants.remove(k);
      _expiryTimers.remove(k)?.cancel();
      return null;
    }
    return grant;
  }

  bool canCaptureInChat(String partnerUsername) =>
      getGrant(partnerUsername)?.canCaptureNow() ?? false;

  Stream<ScreenshotGrant?> watchGrant(String partnerUsername) async* {
    final k = _key(partnerUsername);
    yield getGrant(k);
    yield* _grantController.stream.map((_) => getGrant(k));
  }

  Stream<ScreenshotAccessRequest> get incomingRequests =>
      _requestController.stream;

  /// Called when entering or leaving a chat screen to update `FLAG_SECURE`.
  Future<void> syncScreenSecurityForPartner(String? partnerUsername) async {
    _activeChatPartner = partnerUsername == null ? null : _key(partnerUsername);
    if (_activeChatPartner == null) {
      await ScreenSecurityService.setSecure(true);
      return;
    }
    final allowed = canCaptureInChat(_activeChatPartner!);
    await ScreenSecurityService.setSecure(!allowed);
  }

  /// Request permission from [partnerUsername] and notify them immediately.
  Future<void> requestPermission({
    required String currentUserId,
    required String partnerUsername,
  }) async {
    final me = HashUtils.normalizeUsername(currentUserId);
    final partner = HashUtils.normalizeUsername(partnerUsername);
    await _chatService.sendEphemeralEnvelope(
      EphemeralRelayEnvelope.screenshotRequest(
        senderId: me,
        recipientId: partner,
      ),
    );
  }

  /// Notify [partnerUsername] of an attempt or capture event.
  Future<void> notifyScreenshotAttempt({
    required String currentUserId,
    required String partnerUsername,
    String event = 'attempt',
  }) async {
    final me = HashUtils.normalizeUsername(currentUserId);
    final partner = HashUtils.normalizeUsername(partnerUsername);
    await _chatService.sendEphemeralEnvelope(
      EphemeralRelayEnvelope.screenshotAlert(
        senderId: me,
        recipientId: partner,
        event: event,
      ),
    );
  }

  /// Grant [partnerUsername] screenshot & screen-record access for [option].
  Future<ScreenshotGrant> grantPermission({
    required String currentUserId,
    required String partnerUsername,
    required ScreenshotDurationOption option,
  }) async {
    final me = HashUtils.normalizeUsername(currentUserId);
    final partner = HashUtils.normalizeUsername(partnerUsername);
    final grantId = IdUtils.newId('ssgrant');
    final expiresAt =
        option.duration == null ? null : DateTime.now().toUtc().add(option.duration!);

    final existing = getGrant(partner);
    final grant = ScreenshotGrant(
      grantId: grantId,
      partnerUsername: partner,
      grantedByMe: true,
      grantedToMe: existing?.grantedToMe ?? false,
      expiresAt: expiresAt,
      durationLabel: option.label,
    );

    _setGrant(partner, grant);

    await _chatService.sendEphemeralEnvelope(
      EphemeralRelayEnvelope.screenshotGrant(
        grantId: grantId,
        senderId: me,
        recipientId: partner,
        durationLabel: option.label,
        expiresAt: expiresAt,
      ),
    );
    return grant;
  }

  /// Revoke previously granted screenshot permission from [partnerUsername].
  Future<void> revokePermission({
    required String currentUserId,
    required String partnerUsername,
  }) async {
    final me = HashUtils.normalizeUsername(currentUserId);
    final partner = HashUtils.normalizeUsername(partnerUsername);
    final existing = getGrant(partner);
    if (existing != null) {
      if (existing.grantedToMe) {
        _setGrant(partner, existing.copyWith(grantedByMe: false));
      } else {
        _clearGrant(partner);
      }
    }
    await _chatService.sendEphemeralEnvelope(
      EphemeralRelayEnvelope.screenshotRevoke(
        senderId: me,
        recipientId: partner,
      ),
    );
  }

  /// Handle an inbound sealed screenshot signal from [envelope].
  /// Returns a human-readable notification summary if the user should be alerted.
  Future<({String title, String body})?> handleInboundEnvelope(
    EphemeralRelayEnvelope envelope,
  ) async {
    if (!envelope.isScreenshotSignal) return null;
    final sender = HashUtils.normalizeUsername(envelope.senderId);
    Map<String, dynamic> data = const {};
    try {
      data = jsonDecode(envelope.ciphertextPayload) as Map<String, dynamic>;
    } catch (_) {}

    switch (envelope.envelopeType) {
      case 'screenshot_request':
        _requestController.add(
          ScreenshotAccessRequest(
            senderUsername: sender,
            requestedAt: envelope.timestamp,
          ),
        );
        return (
          title: sender,
          body: '$sender is asking permission to screenshot or screen-record your chat',
        );

      case 'screenshot_grant':
        final grantId = data['grantId'] as String? ?? IdUtils.newId('ssgrant');
        final durationLabel = data['durationLabel'] as String? ?? 'Temporary';
        final rawExp = data['expiresAt'] as String?;
        final expiresAt = rawExp != null ? DateTime.tryParse(rawExp)?.toUtc() : null;
        final existing = getGrant(sender);
        final grant = ScreenshotGrant(
          grantId: grantId,
          partnerUsername: sender,
          grantedToMe: true,
          grantedByMe: existing?.grantedByMe ?? false,
          expiresAt: expiresAt,
          durationLabel: durationLabel,
        );
        _setGrant(sender, grant);
        if (_activeChatPartner == sender) {
          await ScreenSecurityService.setSecure(false);
        }
        return (
          title: sender,
          body: '$sender allowed screenshots for $durationLabel',
        );

      case 'screenshot_revoke':
        final existing = getGrant(sender);
        if (existing != null) {
          if (existing.grantedByMe) {
            _setGrant(sender, existing.copyWith(grantedToMe: false));
          } else {
            _clearGrant(sender);
          }
        }
        if (_activeChatPartner == sender) {
          await ScreenSecurityService.setSecure(true);
        }
        return (
          title: sender,
          body: '$sender revoked screenshot permission',
        );

      case 'screenshot_alert':
        final event = data['event'] as String? ?? 'attempt';
        return (
          title: sender,
          body: event == 'captured'
              ? '$sender took a screenshot of your chat'
              : '$sender tried to take a screenshot of your chat',
        );
    }
    return null;
  }

  void _setGrant(String partner, ScreenshotGrant grant) {
    final k = _key(partner);
    _grants[k] = grant;
    _expiryTimers.remove(k)?.cancel();
    if (grant.expiresAt != null) {
      final remaining = grant.expiresAt!.difference(DateTime.now().toUtc());
      if (remaining > Duration.zero) {
        _expiryTimers[k] = Timer(remaining, () {
          _clearGrant(k);
          if (_activeChatPartner == k) {
            ScreenSecurityService.setSecure(true);
          }
        });
      }
    }
    if (!_grantController.isClosed) _grantController.add(grant);
  }

  void _clearGrant(String partner) {
    final k = _key(partner);
    _grants.remove(k);
    _expiryTimers.remove(k)?.cancel();
    if (!_grantController.isClosed) _grantController.add(null);
  }

  void dispose() {
    for (final t in _expiryTimers.values) {
      t.cancel();
    }
    _expiryTimers.clear();
    _grantController.close();
    _requestController.close();
  }
}

