import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class UserMenuButton extends ConsumerWidget {
  const UserMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final user = ref.watch(authNotifierProvider).user;
    final menuState = ref.watch<UserMenuState>(userMenuStateProvider);
    final notificationsPaused = ref.watch(
      notificationSettingsProvider.select((settings) => settings.isDndActive),
    );

    return GestureDetector(
      key: const ValueKey('user_menu_button'),
      onTap: () {
        showDialog<void>(
          context: context,
          // The card is anchored beside the rail, so it must not dim the whole
          // window: a transparent barrier still closes it on an outside tap.
          barrierColor: Colors.transparent,
          builder: (context) => const UserMenuDialog(),
        );
      },
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _ProfileAvatar(user: user, colors: colors),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: menuState.isAway ? colors.textHint : colors.success,
                shape: BoxShape.circle,
                border: Border.all(color: colors.sidebar, width: 2),
              ),
            ),
          ),
          if (notificationsPaused)
            Positioned(
              top: 0,
              right: 0,
              child: Tooltip(
                message: 'Notifications paused',
                child: Container(
                  key: const ValueKey('user_menu_paused_badge'),
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: colors.background,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.sidebar, width: 1.5),
                  ),
                  child: Icon(
                    Icons.notifications_off_outlined,
                    size: 11,
                    color: colors.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The signed-in user's avatar for the profile button: their photo, or their
/// initials while the photo loads and when it is missing or fails to load.
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.user, required this.colors});

  final User? user;
  final AppPalette colors;

  /// Slack's measurements: a 36 px avatar at the foot of the rail.
  static const double _size = AppSizes.hit36;

  String get _avatarUrl {
    final avatarUrl = user?.avatarUrl.trim() ?? '';
    if (avatarUrl.isNotEmpty) return avatarUrl;
    return user?.defaultAvatarUrl.trim() ?? '';
  }

  String get _displayName {
    final fullName = user?.fullname.trim() ?? '';
    return fullName.isNotEmpty ? fullName : (user?.username ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final url = _avatarUrl;
    final initials = Text(
      avatarInitials(_displayName),
      key: const ValueKey('user_menu_avatar_initials'),
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
    );

    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: initials),
          if (url.isNotEmpty)
            Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}
