import 'package:zedu/core/core.dart';

class ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final AppPalette colors;
  final bool isActive;

  const ToolbarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.colors,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      // The toolbar row sits at the bottom of the composer, so a below
      // tooltip lands on the window edge where it is clipped.
      preferBelow: false,
      verticalOffset: 4,
      // 28 px boxes, 4 px apart (docs/STYLE_GUIDE.md 6.6).
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.r6),
          child: AnimatedContainer(
            duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            width: AppSizes.hit28,
            height: AppSizes.hit28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isActive
                  ? colors.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.r6),
            ),
            child: Icon(
              icon,
              size: AppSizes.icon20,
              color: isActive
                  ? colors.primary
                  : colors.textPrimary.withValues(alpha: 0.75),
            ),
          ),
        ),
      ),
    );
  }
}
