import 'package:flutter/material.dart';
import 'package:chatbox/core/theme/app_theme.dart';

/// Custom floating pill-shaped header widget
class ChatHeader extends StatelessWidget {
  final String partnerName;
  final VoidCallback? onSendLuv;
  final VoidCallback? onSignOut;
  final VoidCallback? onBackPressed;
  final String? currentUsername;
  final bool isTyping;
  final String? presenceText;
  final VoidCallback? onShareConversation;
  final VoidCallback? onOpenCoupleSpace;
  final VoidCallback? onOpenMemories;
  final VoidCallback? onVoiceCall;
  final VoidCallback? onVideoCall;
  final VoidCallback? onScreenshotOptions;
  final bool showScreenshotActiveDot;
  final VoidCallback? onTapScreenshotDot;

  const ChatHeader({
    super.key,
    required this.partnerName,
    this.onSendLuv,
    this.onSignOut,
    this.onBackPressed,
    this.currentUsername,
    this.isTyping = false,
    this.presenceText,
    this.onShareConversation,
    this.onOpenCoupleSpace,
    this.onOpenMemories,
    this.onVoiceCall,
    this.onVideoCall,
    this.onScreenshotOptions,
    this.showScreenshotActiveDot = false,
    this.onTapScreenshotDot,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedName = partnerName.trim();
    final cleanPartnerName = trimmedName.replaceFirst(RegExp(r'^@+'), '').trim();
    final initial = cleanPartnerName.isNotEmpty
        ? cleanPartnerName[0].toUpperCase()
        : '?';

    final canPop = Navigator.of(context).canPop();
    final hasMoreOptions = onShareConversation != null ||
        onOpenMemories != null ||
        onOpenCoupleSpace != null ||
        onScreenshotOptions != null ||
        onSignOut != null;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF383838),
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              /// Leading Back Button if pushed on stack
              if (onBackPressed != null || canPop) ...[
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 18),
                  tooltip: 'Back to Inbox',
                  onPressed: onBackPressed ?? () => Navigator.of(context).pop(),
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.only(right: 8),
                ),
              ],

              /// Leading Profile Avatar
              CircleAvatar(
                radius: 16,
                backgroundColor: Colors.white,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 10),

              /// Partner Name Title & optional presence/typing subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      partnerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (isTyping)
                      const Text(
                        'typing...',
                        style: TextStyle(
                          color: AppTheme.rose,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontStyle: FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else if (presenceText != null && presenceText!.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (presenceText == 'online') ...[
                            Container(
                              width: 6,
                              height: 6,
                              margin: const EdgeInsets.only(right: 4),
                              decoration: const BoxDecoration(
                                color: Color(0xFF00E676),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          Flexible(
                            child: Text(
                              presenceText!,
                              style: TextStyle(
                                color: presenceText == 'online'
                                    ? const Color(0xFF00E676)
                                    : Colors.white54,
                                fontSize: 11,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    else if (currentUsername != null)
                      Text(
                        'as $currentUsername',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 4),

              if (onVoiceCall != null)
                IconButton(
                  icon: const Icon(Icons.call_outlined, color: Colors.white70, size: 20),
                  tooltip: 'Voice call',
                  onPressed: onVoiceCall,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                ),

              if (onVideoCall != null)
                IconButton(
                  icon: const Icon(Icons.videocam_outlined, color: Colors.white70, size: 22),
                  tooltip: 'Video call',
                  onPressed: onVideoCall,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                ),

              if (showScreenshotActiveDot)
                _BlinkingScreenshotDot(onTap: onTapScreenshotDot),

              /// Consolidated More Options Menu
              if (hasMoreOptions) ...[
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Colors.white70, size: 20),
                  tooltip: 'More options',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  color: const Color(0xFF282828),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFF444444), width: 0.8),
                  ),
                  onSelected: (value) {
                    switch (value) {
                      case 'couple':
                        onOpenCoupleSpace?.call();
                        break;
                      case 'memories':
                        onOpenMemories?.call();
                        break;
                      case 'share':
                        onShareConversation?.call();
                        break;
                      case 'screenshot':
                        onScreenshotOptions?.call();
                        break;
                      case 'signout':
                        onSignOut?.call();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    if (onOpenCoupleSpace != null)
                      const PopupMenuItem(
                        value: 'couple',
                        child: Row(
                          children: [
                            Icon(Icons.favorite_rounded, color: Color(0xFFFF4081), size: 18),
                            SizedBox(width: 10),
                            Text('Couple space', style: TextStyle(color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                    if (onOpenMemories != null)
                      const PopupMenuItem(
                        value: 'memories',
                        child: Row(
                          children: [
                            Icon(Icons.photo_library_outlined, color: Color(0xFF00E676), size: 18),
                            SizedBox(width: 10),
                            Text('Memories', style: TextStyle(color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                    if (onShareConversation != null)
                      const PopupMenuItem(
                        value: 'share',
                        child: Row(
                          children: [
                            Icon(Icons.share_outlined, color: AppTheme.rose, size: 18),
                            SizedBox(width: 10),
                            Text('Share chat', style: TextStyle(color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                    if (onScreenshotOptions != null)
                      const PopupMenuItem(
                        value: 'screenshot',
                        child: Row(
                          children: [
                            Icon(Icons.screenshot_monitor_outlined, color: Colors.white70, size: 18),
                            SizedBox(width: 10),
                            Text('Screenshot access', style: TextStyle(color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                    if (onSignOut != null)
                      const PopupMenuItem(
                        value: 'signout',
                        child: Row(
                          children: [
                            Icon(Icons.logout, color: Colors.white70, size: 18),
                            SizedBox(width: 10),
                            Text('Sign out', style: TextStyle(color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BlinkingScreenshotDot extends StatefulWidget {
  final VoidCallback? onTap;

  const _BlinkingScreenshotDot({this.onTap});

  @override
  State<_BlinkingScreenshotDot> createState() => _BlinkingScreenshotDotState();
}

class _BlinkingScreenshotDotState extends State<_BlinkingScreenshotDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Screenshot access active',
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: FadeTransition(
            opacity: _opacity,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B30),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF3B30).withValues(alpha: 0.6),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
