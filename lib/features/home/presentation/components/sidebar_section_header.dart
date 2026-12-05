import 'package:zedu/core/core.dart';

/// A section heading in the Home sidebar ("Channels", "Direct messages",
/// "People"), laid out like Slack's: a 16 px section icon, then the label.
///
/// When the section can collapse ([onToggle] set), hovering swaps the icon
/// for a disclosure caret, and a collapsed section always shows the caret.
class SidebarSectionHeader extends StatefulWidget {
  const SidebarSectionHeader({
    super.key,
    required this.label,
    required this.icon,
    this.expanded = true,
    this.onToggle,
    this.trailing,
    // Slack's measurements: 27 px from the last row's text to the next
    // section's label. Off the 4 px grid on purpose.
    this.topGap = 10,
  });

  final String label;

  /// The section's own icon, shown while the section is open.
  final Widget icon;
  final bool expanded;
  final VoidCallback? onToggle;

  /// An action at the end of the row, such as "…" or "New message". It is
  /// laid out in a [AppSizes.hit28] box so the row stays 28 px tall.
  final Widget? trailing;

  /// Space above the row, separating it from the section before.
  final double topGap;

  @override
  State<SidebarSectionHeader> createState() => _SidebarSectionHeaderState();
}

class _SidebarSectionHeaderState extends State<SidebarSectionHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = colors.onPrimary.withValues(alpha: 0.7);
    final canToggle = widget.onToggle != null;
    final showCaret = !widget.expanded || (canToggle && _hovered);
    final borderRadius = BorderRadius.circular(AppRadii.r6);

    final row = SizedBox(
      height: AppSizes.sidebarRow,
      child: Row(
        children: [
          const SizedBox(width: AppSpacing.s8),
          SizedBox.square(
            dimension: AppSizes.sidebarSectionIcon,
            child: Center(
              child: showCaret
                  ? Icon(
                      widget.expanded
                          ? Icons.arrow_drop_down
                          : Icons.arrow_right,
                      color: foreground,
                      size: AppSizes.icon20,
                    )
                  : IconTheme(
                      data: IconThemeData(
                        color: foreground,
                        size: AppSizes.sidebarSectionIcon,
                      ),
                      child: KeyedSubtree(
                        key: const Key('sidebar_section_icon'),
                        child: widget.icon,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body.copyWith(color: foreground),
            ),
          ),
          if (widget.trailing != null)
            SizedBox.square(
              dimension: AppSizes.hit28,
              child: Center(child: widget.trailing),
            ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s8,
        widget.topGap,
        AppSpacing.s8,
        0,
      ),
      child: canToggle
          ? Semantics(
              button: true,
              expanded: widget.expanded,
              child: InkWell(
                borderRadius: borderRadius,
                hoverColor: colors.onPrimary.withValues(alpha: 0.1),
                onHover: (hovering) => setState(() => _hovered = hovering),
                onTap: widget.onToggle,
                child: row,
              ),
            )
          : row,
    );
  }
}

/// Slack's channel-section icon: a "#" inside a 14 px rounded square.
class SidebarChannelsSectionIcon extends StatelessWidget {
  const SidebarChannelsSectionIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return Container(
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: color ?? Colors.white, width: 1.5),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Icon(Icons.tag, size: 10, color: color),
    );
  }
}
