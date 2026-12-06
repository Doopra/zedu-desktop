import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// Widest the profile menu card grows, so it does not crowd the workspace.
const double _maxCardWidth = 288;

/// Narrowest the card shrinks to on small desktop windows.
const double _minCardWidth = 240;

/// Gap between the sidebar rail and the card's left edge.
const double _railGap = 8;

/// Horizontal padding shared by the card's rows and menu items.
const double _cardHorizontalPadding = 12;

class UserMenuDialog extends ConsumerStatefulWidget {
  const UserMenuDialog({super.key});

  @override
  ConsumerState<UserMenuDialog> createState() => _UserMenuDialogState();
}

class _UserMenuDialogState extends ConsumerState<UserMenuDialog> {
  bool _showPauseOptions = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final authUser = ref.watch(authNotifierProvider).user;
    final balance = ref.watch(orgCreditBalanceProvider);
    final workspaceName = ref
        .watch(workspaceProvider.select((s) => s.selectedWorkspace?.name))
        ?.trim();
    // As Slack's menu does. Web's "Invite your cohort" opens a referral link
    // dialog the desktop app doesn't have; this opens the workspace invite.
    final inviteTitle = workspaceName == null || workspaceName.isEmpty
        ? 'Invite people'
        : 'Invite people to $workspaceName';
    final settings = ref.watch(notificationSettingsProvider);
    final displayName = authUser?.fullname ?? 'AnonymousUser';
    final status = authUser?.status ?? UserStatus.empty;
    final isOnline = status.online;
    final pausedUntil = settings.isDndActive ? settings.dndUntil : null;
    final menuHighlight = colors.menuHighlight;

    // Sit the card just outside the rail and keep it inside the window: it
    // grows to [_maxCardWidth] and shrinks on windows too narrow for that.
    final cardWidth =
        (MediaQuery.sizeOf(context).width -
                AppSidebarRail.width -
                _railGap -
                16)
            .clamp(_minCardWidth, _maxCardWidth)
            .toDouble();

    return Dialog(
      insetPadding: const EdgeInsets.only(
        left: AppSidebarRail.width + _railGap,
        right: 16,
        bottom: 24,
      ),
      alignment: Alignment.bottomLeft,
      backgroundColor: colors.background,
      child: Container(
        key: const ValueKey('user_menu_card'),
        width: cardWidth,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Anchor focus inside the menu as it opens, so the first Tab
              // lands on the status row rather than walking the app behind it.
              const Focus(
                autofocus: true,
                debugLabel: 'profile menu focus',
                child: SizedBox.shrink(),
              ),
              // ── Profile header ─────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _cardHorizontalPadding,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    // Avatar with presence dot overlay
                    Stack(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: colors.sidebar,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: _UserMenuAvatar(
                            avatarUrl: authUser?.avatarUrl ?? '',
                            displayName: displayName,
                          ),
                        ),
                        Positioned(
                          bottom: 2,
                          right: 2,
                          child: PresenceDot(online: isOnline, size: 12),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          // Presence label
                          Text(
                            isOnline ? 'Active' : 'Away',
                            style: TextStyle(
                              color: isOnline
                                  ? colors.presenceActive
                                  : colors.textHint,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.auto_awesome,
                                size: 14,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  aiCreditsLabel(balance),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.primary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Divider(height: 0, color: colors.divider),
              const SizedBox(height: 8),

              // ── Custom status row ──────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _cardHorizontalPadding,
                ),
                child: _HighlightedInkWell(
                  highlightColor: menuHighlight,
                  onTap: () async {
                    Navigator.pop(context);
                    await showDialog<void>(
                      context: context,
                      builder: (_) => const SetStatusDialog(),
                    );
                  },
                  builder: (active) => Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: active
                            ? colors.onPrimary.withValues(alpha: 0.35)
                            : colors.divider,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        if (status.hasCustomStatus)
                          Text(
                            status.emoji ?? '😶',
                            style: const TextStyle(fontSize: 18),
                          )
                        else if (active)
                          const Text(
                            '😊',
                            key: ValueKey('status_hover_emoji'),
                            style: TextStyle(fontSize: 17),
                          )
                        else
                          Icon(
                            Icons.sentiment_satisfied_alt_outlined,
                            color: colors.textHint,
                            size: 20,
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            status.hasCustomStatus
                                ? (status.text ?? 'Status set')
                                : 'Update your status',
                            style: TextStyle(
                              color: active
                                  ? colors.onPrimary
                                  : (status.hasCustomStatus
                                        ? colors.textPrimary
                                        : colors.textHint),
                              fontSize: 13,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // ── Clear status (only visible when status is set) ─────────────
              if (status.hasCustomStatus)
                _MenuItemButton(
                  icon: Icons.clear_all_outlined,
                  label: 'Clear status',
                  onTap: () async {
                    Navigator.pop(context);
                    await ref.read(authNotifierProvider.notifier).clearStatus();
                  },
                ),

              // ── Set yourself as active / away toggle ──────────────────────
              _MenuItemButton(
                icon: isOnline
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                label: isOnline
                    ? 'Set yourself as away'
                    : 'Set yourself as active',
                iconColor: isOnline ? colors.presenceActive : colors.textHint,
                onTap: () async {
                  // Capture everything needed before the menu closes: once
                  // the dialog route is disposed, neither `context` nor `ref`
                  // may be touched again. The outcome carries its own error
                  // message, so nothing is re-read from the widget tree.
                  final overlay = Overlay.of(context, rootOverlay: true);
                  final notifier = ref.read(authNotifierProvider.notifier);
                  Navigator.pop(context);
                  final outcome = await notifier.toggleOnlineStatus();
                  switch (outcome) {
                    case PresenceFailed(:final message):
                      if (!overlay.mounted) return;
                      AppToastService.showWith(
                        overlay,
                        type: AppToastType.error,
                        message: message,
                      );
                    case PresenceConfirmed() || PresenceSkipped():
                      break;
                  }
                },
              ),

              // ── Pause notifications ────────────────────────────────────────
              if (pausedUntil != null)
                _MenuItemButton(
                  icon: Icons.notifications_active_outlined,
                  label: 'Resume notifications',
                  subtitle: _pausedUntilLabel(context, pausedUntil),
                  onTap: () {
                    final notifier = ref.read(
                      notificationSettingsProvider.notifier,
                    );
                    Navigator.pop(context);
                    notifier.clearDndMode();
                  },
                )
              else ...[
                _MenuItemButton(
                  icon: Icons.notifications_off_outlined,
                  label: 'Pause notifications',
                  trailingBuilder: (active) => Icon(
                    _showPauseOptions ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: active ? colors.onPrimary : colors.textHint,
                  ),
                  onTap: () =>
                      setState(() => _showPauseOptions = !_showPauseOptions),
                ),
                if (_showPauseOptions)
                  _PauseDurationPicker(onSelected: _pauseFor),
              ],
              const SizedBox(height: 8),
              Divider(height: 0, color: colors.divider),
              const SizedBox(height: 8),

              // ── Settings shortcuts ─────────────────────────────────────────
              _MenuItemButton(
                icon: Icons.person_outline,
                label: 'Profile…',
                onTap: () {
                  Navigator.pop(context);
                  ref.read(personalProfilePanelProvider.notifier).state = true;
                  if (context.mounted) {
                    context.go(AppRouter.home);
                  }
                },
              ),
              _MenuItemButton(
                icon: Icons.settings_outlined,
                label: 'Preferences…',
                onTap: () {
                  final notifier = ref.read(
                    userProfileNotifierProvider.notifier,
                  );
                  Navigator.pop(context);
                  notifier.selectSection(UserProfileSection.appearance);
                  if (context.mounted) context.go(AppRouter.profile);
                },
              ),
              _MenuItemButton(
                icon: Icons.manage_accounts_outlined,
                label: 'Account settings',
                onTap: () {
                  final notifier = ref.read(
                    userProfileNotifierProvider.notifier,
                  );
                  Navigator.pop(context);
                  notifier.selectSection(UserProfileSection.account);
                  if (context.mounted) context.go(AppRouter.profile);
                },
              ),
              const SizedBox(height: 8),
              Divider(height: 0, color: colors.divider),
              const SizedBox(height: 8),

              // ── Invite, credits and help ───────────────────────────────────
              _MenuItemButton(
                icon: Icons.person_add_alt_1_outlined,
                label: inviteTitle,
                onTap: () {
                  // Closing the menu deactivates this context, so open the
                  // dialog from the navigator instead.
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  showDialog<void>(
                    context: navigator.context,
                    builder: (_) => InviteTeammatesModal(title: inviteTitle),
                  );
                },
              ),
              _MenuItemButton(
                icon: Icons.shopping_cart_outlined,
                label: 'Buy AI credits',
                isHighlight: true,
                onTap: () {
                  Navigator.pop(context);
                  if (context.mounted) context.go(AppRouter.buyCredits);
                },
              ),
              _MenuItemButton(
                icon: Icons.keyboard_outlined,
                label: 'Keyboard shortcuts',
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  showDialog<void>(
                    context: navigator.context,
                    builder: (_) => const KeyboardShortcutsDialog(),
                  );
                },
              ),
              const SizedBox(height: 8),
              Divider(height: 0, color: colors.divider),
              const SizedBox(height: 8),

              // ── Help and legal ─────────────────────────────────────────────
              _MenuItemButton(
                icon: Icons.flag_outlined,
                label: 'Report a problem',
                onTap: () async {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  await reportContent(
                    navigator.context,
                    subject: 'Report a problem in Zedu',
                    details: 'Describe the person, message or problem:',
                  );
                },
              ),
              _MenuItemButton(
                icon: Icons.description_outlined,
                label: 'Terms of Service',
                onTap: () {
                  Navigator.pop(context);
                  launchUrl(Uri.parse(kTermsUrl));
                },
              ),
              _MenuItemButton(
                icon: Icons.privacy_tip_outlined,
                label: 'Privacy Policy',
                onTap: () {
                  Navigator.pop(context);
                  launchUrl(Uri.parse(kPrivacyUrl));
                },
              ),
              const SizedBox(height: 8),
              Divider(height: 0, color: colors.divider),
              const SizedBox(height: 8),

              // ── Sign out ───────────────────────────────────────────────────
              // Ends the whole Zedu session, not just this workspace, so the
              // label names Zedu rather than the current organisation.
              _MenuItemButton(
                icon: Icons.logout_rounded,
                label: 'Sign out of Zedu',
                isError: true,
                onTap: () async {
                  Navigator.pop(context);
                  await ref.read(authNotifierProvider.notifier).logout();
                  if (context.mounted) context.go(AppRouter.login);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _pauseFor(Duration duration) {
    final notifier = ref.read(notificationSettingsProvider.notifier);
    Navigator.pop(context);
    notifier.setDndMode(duration);
  }
}

/// Draws the purple highlight itself, rather than relying on InkWell's
/// themed hover colour, so the profile menu looks the same on every desktop.
class _HighlightedInkWell extends StatefulWidget {
  const _HighlightedInkWell({
    required this.builder,
    required this.onTap,
    required this.highlightColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  final Widget Function(bool active) builder;
  final VoidCallback onTap;
  final Color highlightColor;
  final BorderRadius borderRadius;

  @override
  State<_HighlightedInkWell> createState() => _HighlightedInkWellState();
}

class _HighlightedInkWellState extends State<_HighlightedInkWell> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _focused;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: active ? widget.highlightColor : Colors.transparent,
          borderRadius: widget.borderRadius,
        ),
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: widget.borderRadius,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onFocusChange: (focused) => setState(() => _focused = focused),
          onTap: widget.onTap,
          child: widget.builder(active),
        ),
      ),
    );
  }
}

// ── Internal helper widget ─────────────────────────────────────────────────────

class _MenuItemButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final Widget Function(bool active)? trailingBuilder;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool isHighlight;
  final bool isError;

  const _MenuItemButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.trailingBuilder,
    this.iconColor,
    this.isHighlight = false,
    this.isError = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return _HighlightedInkWell(
      highlightColor: colors.menuHighlight,
      onTap: onTap,
      builder: (active) {
        final itemColor = active
            ? colors.onPrimary
            : (isError
                  ? colors.error
                  : (isHighlight ? colors.accent : colors.textPrimary));
        final resolvedIconColor = active
            ? colors.onPrimary
            : (iconColor ?? itemColor);

        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _cardHorizontalPadding,
            vertical: 8,
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: resolvedIconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: itemColor,
                        fontSize: 13,
                        fontWeight: isHighlight || isError
                            ? FontWeight.w500
                            : FontWeight.normal,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: active
                              ? colors.onPrimary.withValues(alpha: 0.75)
                              : colors.textHint,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingBuilder != null) ...[
                const SizedBox(width: 8),
                trailingBuilder!(active),
              ],
            ],
          ),
        );
      },
    );
  }
}

const _pauseChoices = <({String label, Duration? duration})>[
  (label: '1 hour', duration: Duration(hours: 1)),
  (label: '30 minutes', duration: Duration(minutes: 30)),
  (label: '2 hours', duration: Duration(hours: 2)),
  (label: 'Until tomorrow morning', duration: null),
];

class _PauseDurationPicker extends StatelessWidget {
  const _PauseDurationPicker({required this.onSelected});

  final ValueChanged<Duration> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _cardHorizontalPadding + 32,
        2,
        _cardHorizontalPadding,
        4,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colors.primaryBg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            for (var i = 0; i < _pauseChoices.length; i++) ...[
              if (i > 0) Divider(height: 0, color: colors.divider),
              _PauseDurationOption(
                label: _pauseChoices[i].label,
                onTap: () => onSelected(
                  _pauseChoices[i].duration ?? _durationUntilTomorrowMorning(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PauseDurationOption extends StatelessWidget {
  const _PauseDurationOption({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _HighlightedInkWell(
      highlightColor: colors.menuHighlight,
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      builder: (active) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? colors.onPrimary : colors.textPrimary,
                  fontSize: 13,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 16,
              color: active ? colors.onPrimary : colors.textHint,
            ),
          ],
        ),
      ),
    );
  }
}

class _UserMenuAvatar extends StatelessWidget {
  const _UserMenuAvatar({required this.avatarUrl, required this.displayName});

  final String avatarUrl;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl.trim();
    if (url.isEmpty) return _initials();

    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _initials(),
    );
  }

  Widget _initials() {
    return Center(
      child: Text(
        _initialsFor(displayName),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String _initialsFor(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .take(2);
  if (parts.isEmpty) return '?';
  return parts.map((part) => part.characters.first.toUpperCase()).join();
}

Duration _durationUntilTomorrowMorning() {
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 8);
  return tomorrow.difference(now);
}

String _pausedUntilLabel(BuildContext context, DateTime until) {
  final localizations = MaterialLocalizations.of(context);
  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(until),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(until.year, until.month, until.day);
  if (day == today) return 'Paused until $time';
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  if (day == tomorrow) return 'Paused until tomorrow at $time';
  return 'Paused until ${localizations.formatShortDate(until)} at $time';
}
