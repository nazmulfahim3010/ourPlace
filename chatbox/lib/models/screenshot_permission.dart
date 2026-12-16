/// Supported durations for granting screenshot & screen-record access.
enum ScreenshotDurationOption {
  min10(Duration(minutes: 10), '10 minutes'),
  min15(Duration(minutes: 15), '15 minutes'),
  min30(Duration(minutes: 30), '30 minutes'),
  hour1(Duration(hours: 1), '1 hour'),
  hour2(Duration(hours: 2), '2 hours'),
  untilChanged(null, 'Until I change it');

  final Duration? duration;
  final String label;

  const ScreenshotDurationOption(this.duration, this.label);
}

/// Active screenshot / screen-record permission state for one chat partner.
class ScreenshotGrant {
  final String grantId;
  final String partnerUsername;
  final bool grantedToMe;
  final bool grantedByMe;
  final DateTime? expiresAt;
  final String durationLabel;

  const ScreenshotGrant({
    required this.grantId,
    required this.partnerUsername,
    this.grantedToMe = false,
    this.grantedByMe = false,
    this.expiresAt,
    required this.durationLabel,
  });

  bool get isUntilChanged => expiresAt == null;

  bool isActive([DateTime? now]) {
    if (!grantedToMe && !grantedByMe) return false;
    final current = now ?? DateTime.now().toUtc();
    return expiresAt == null || current.isBefore(expiresAt!);
  }

  bool canCaptureNow([DateTime? now]) {
    if (!grantedToMe) return false;
    final current = now ?? DateTime.now().toUtc();
    return expiresAt == null || current.isBefore(expiresAt!);
  }

  String remainingLabel([DateTime? now]) {
    if (expiresAt == null) return 'Until changed';
    final diff = expiresAt!.difference(now ?? DateTime.now().toUtc());
    if (diff.isNegative) return 'Expired';
    if (diff.inMinutes >= 60) {
      final h = diff.inHours;
      final m = diff.inMinutes.remainder(60);
      return m > 0 ? '${h}h ${m}m left' : '${h}h left';
    }
    final mins = diff.inMinutes;
    return mins > 0 ? '${mins}m left' : '${diff.inSeconds}s left';
  }

  ScreenshotGrant copyWith({
    String? grantId,
    String? partnerUsername,
    bool? grantedToMe,
    bool? grantedByMe,
    DateTime? expiresAt,
    bool clearExpiry = false,
    String? durationLabel,
  }) {
    return ScreenshotGrant(
      grantId: grantId ?? this.grantId,
      partnerUsername: partnerUsername ?? this.partnerUsername,
      grantedToMe: grantedToMe ?? this.grantedToMe,
      grantedByMe: grantedByMe ?? this.grantedByMe,
      expiresAt: clearExpiry ? null : (expiresAt ?? this.expiresAt),
      durationLabel: durationLabel ?? this.durationLabel,
    );
  }
}

/// Incoming screenshot permission request from a partner.
class ScreenshotAccessRequest {
  final String senderUsername;
  final DateTime requestedAt;

  const ScreenshotAccessRequest({
    required this.senderUsername,
    required this.requestedAt,
  });
}

