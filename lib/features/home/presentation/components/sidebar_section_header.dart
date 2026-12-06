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

/// A one-line link in the Home sidebar, laid out like a section heading,
/// such as Slack's "Threads" row at the top.
class SidebarLinkRow extends StatelessWidget {
  const SidebarLinkRow({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.unread = 0,
    this.topGap = 0,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  /// Whether the row's view is the one open, which Slack fills.
  final bool selected;

  /// Unseen items: the label turns bold and a count shows at the end.
  final int unread;

  final double topGap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final emphasised = selected || unread > 0;
    final foreground = colors.onPrimary.withValues(alpha: emphasised ? 1 : 0.7);
    final borderRadius = BorderRadius.circular(AppRadii.r6);
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.s8, topGap, AppSpacing.s8, 0),
      child: Ink(
        height: AppSizes.sidebarRow,
        decoration: BoxDecoration(
          color: selected ? colors.primary : Colors.transparent,
          borderRadius: borderRadius,
        ),
        child: InkWell(
          borderRadius: borderRadius,
          hoverColor: colors.onPrimary.withValues(alpha: 0.1),
          onTap: onTap,
          child: Row(
            children: [
              const SizedBox(width: AppSpacing.s8),
              SizedBox.square(
                dimension: AppSizes.sidebarSectionIcon,
                child: Icon(
                  icon,
                  color: foreground,
                  size: AppSizes.sidebarSectionIcon,
                ),
              ),
              const SizedBox(width: AppSpacing.s8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (emphasised
                              ? AppTextStyles.bodyStrong
                              : AppTextStyles.body)
                          .copyWith(color: foreground),
                ),
              ),
              if (unread > 0)
                Container(
                  height: AppSizes.badge,
                  constraints: const BoxConstraints(minWidth: AppSizes.badge),
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(AppSizes.badge / 2),
                  ),
                  child: Text(
                    unread.unreadBadgeText,
                    style: AppTextStyles.badge.copyWith(
                      color: colors.textPrimary,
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

/// The outlined "View all channels" / "View all DMs" button that ends a
/// sidebar section, as on Zedu's web app: an 8 px inset, radius 8, a 1 px
/// border, the label at 8 px and a chevron at the right.
class SidebarViewAllButton extends StatelessWidget {
  const SidebarViewAllButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = colors.onPrimary.withValues(alpha: 0.9);
    final borderRadius = BorderRadius.circular(AppRadii.r8);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s8,
        AppSpacing.s4,
        AppSpacing.s8,
        0,
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(color: colors.onPrimary.withValues(alpha: 0.15)),
        ),
        child: InkWell(
          borderRadius: borderRadius,
          hoverColor: colors.onPrimary.withValues(alpha: 0.1),
          onTap: onTap,
          child: SizedBox(
            height: 30,
            child: Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.s8,
                right: AppSpacing.s4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(color: foreground),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: foreground,
                    size: AppSizes.icon16,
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
