import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class TopUserMenu extends ConsumerWidget {
  final String userName;
  final Color? backgroundColor;

  const TopUserMenu({super.key, required this.userName, this.backgroundColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final balance = ref.watch(orgCreditBalanceProvider);
    final highlight = colors.menuHighlight;

    return PopupMenuButton<String>(
      offset: const Offset(0, 40),
      onSelected: (value) async {
        if (value == 'buy_credits') {
          if (context.mounted) {
            context.go(AppRouter.buyCredits);
          }
        } else if (value == 'profile') {
          // Toggle the personal profile panel overlay and ensure home route is active
          ref.read(personalProfilePanelProvider.notifier).state = true;
          if (context.mounted) {
            context.go(AppRouter.home);
          }
        } else if (value == 'preferences') {
          if (context.mounted) {
            context.go(AppRouter.profile);
          }
        } else if (value == 'terms') {
          await launchUrl(Uri.parse(kTermsUrl));
        } else if (value == 'privacy') {
          await launchUrl(Uri.parse(kPrivacyUrl));
        } else if (value == 'report') {
          if (context.mounted) {
            await reportContent(
              context,
              subject: 'Report a problem in Zedu',
              details: 'Describe the person, message or problem:',
            );
          }
        } else if (value == 'logout') {
          await ref.read(authNotifierProvider.notifier).logout();
          if (context.mounted) {
            context.go(AppRouter.login);
          }
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          child: _ProfilePopupRow(
            keyName: 'ai_credits',
            icon: Icons.auto_awesome,
            label: 'AI Credits: $balance',
            iconColor: colors.primary,
            textColor: colors.textPrimary,
            fontWeight: FontWeight.w600,
            highlightColor: highlight,
          ),
        ),
        PopupMenuItem(
          value: 'buy_credits',
          child: _ProfilePopupRow(
            keyName: 'buy_credits',
            icon: Icons.shopping_cart_outlined,
            label: 'Buy AI credits',
            iconColor: colors.primary,
            textColor: colors.primary,
            fontWeight: FontWeight.w500,
            highlightColor: highlight,
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'profile',
          child: _ProfilePopupRow(
            keyName: 'profile',
            icon: Icons.person_outline,
            label: 'Profile',
            iconColor: colors.textPrimary,
            textColor: colors.textPrimary,
            highlightColor: highlight,
          ),
        ),
        PopupMenuItem(
          value: 'preferences',
          child: _ProfilePopupRow(
            keyName: 'preferences',
            icon: Icons.settings_outlined,
            label: 'Preferences',
            iconColor: colors.textPrimary,
            textColor: colors.textPrimary,
            highlightColor: highlight,
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'report',
          child: _ProfilePopupRow(
            keyName: 'report',
            icon: Icons.flag_outlined,
            label: 'Report a problem',
            iconColor: colors.textPrimary,
            textColor: colors.textPrimary,
            highlightColor: highlight,
          ),
        ),
        PopupMenuItem(
          value: 'terms',
          child: _ProfilePopupRow(
            keyName: 'terms',
            icon: Icons.description_outlined,
            label: 'Terms of Service',
            iconColor: colors.textPrimary,
            textColor: colors.textPrimary,
            highlightColor: highlight,
          ),
        ),
        PopupMenuItem(
          value: 'privacy',
          child: _ProfilePopupRow(
            keyName: 'privacy',
            icon: Icons.privacy_tip_outlined,
            label: 'Privacy Policy',
            iconColor: colors.textPrimary,
            textColor: colors.textPrimary,
            highlightColor: highlight,
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'logout',
          child: _ProfilePopupRow(
            keyName: 'logout',
            icon: Icons.logout_rounded,
            label: 'Logout',
            iconColor: colors.error,
            textColor: colors.error,
            highlightColor: highlight,
          ),
        ),
      ],
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: backgroundColor ?? colors.onPrimary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Center(
                child: Text(
                  'ZU',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              userName,
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down,
              color: colors.onPrimary.withValues(alpha: 0.7),
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfilePopupRow extends StatefulWidget {
  const _ProfilePopupRow({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.textColor,
    required this.highlightColor,
    this.fontWeight = FontWeight.normal,
  });

  final String keyName;
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color textColor;
  final Color highlightColor;
  final FontWeight fontWeight;

  @override
  State<_ProfilePopupRow> createState() => _ProfilePopupRowState();
}

class _ProfilePopupRowState extends State<_ProfilePopupRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onPrimary = context.colors.onPrimary;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        key: ValueKey('profile_menu_row_${widget.keyName}'),
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: _hovered ? widget.highlightColor : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 20,
                color: _hovered ? onPrimary : widget.iconColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _hovered ? onPrimary : widget.textColor,
                    fontWeight: widget.fontWeight,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
