import 'package:zedu/core/core.dart';

/// The pill at the centre of a day divider, and of the pinned day label:
/// Slack's measurements, 30 px tall and fully rounded, with a 1 px border.
class DayPill extends StatelessWidget {
  const DayPill({super.key, required this.label, this.elevated = false});

  final String label;

  /// The pinned copy floats over messages, so it gets a slight shadow.
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.background,
      elevation: elevated ? 1 : 0,
      shape: StadiumBorder(side: BorderSide(color: colors.divider)),
      child: SizedBox(
        height: 30,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          // Hugs the label: an aligned Container would stretch the pill
          // across the whole list.
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              style: AppTextStyles.secondaryStrong.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line with the day's label, above the first message of each day. The
/// line runs the full width of the message area, past the list's 20 px side
/// padding, as in Slack.
class ChannelDayDivider extends StatelessWidget {
  const ChannelDayDivider({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Slack's measurements: 45 px from the pill's top to the next
      // sender's name.
      padding: const EdgeInsets.only(top: AppSpacing.s8, bottom: AppSpacing.s4),
      child: Semantics(
        header: true,
        child: SizedBox(
          height: 30,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned(
                left: -AppSpacing.s20,
                right: -AppSpacing.s20,
                top: 15,
                child: Container(height: 1, color: context.colors.divider),
              ),
              DayPill(label: label),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tracks which day is at the top of a message list, for [PinnedDayLabel].
///
/// Each list item registers through [DayTrackedItem]. After a scroll or a
/// rebuild, [update] finds the item crossing the top of the list's viewport
/// (the widget keyed [viewportKey]) and publishes its day's label, unless
/// that item's own divider is still in view.
class DayPinController {
  DayPinController();

  final viewportKey = GlobalKey();
  final label = ValueNotifier<String?>(null);
  final _items = <_DayTrackedItemState>{};
  bool _scheduled = false;
  bool _disposed = false;

  void _add(_DayTrackedItemState item) {
    _items.add(item);
    scheduleUpdate();
  }

  void _remove(_DayTrackedItemState item) {
    _items.remove(item);
    scheduleUpdate();
  }

  /// Runs [update] after the current frame, once per frame.
  void scheduleUpdate() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      update();
    });
  }

  void update() {
    if (_disposed) return;
    final viewport =
        viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.attached || !viewport.hasSize) {
      label.value = null;
      return;
    }
    final top = viewport.localToGlobal(Offset.zero).dy;
    String? next;
    for (final item in _items) {
      final box = item.context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final y0 = box.localToGlobal(Offset.zero).dy - top;
      final y1 = y0 + box.size.height;
      if (y0 > 0 || y1 <= 0) continue;
      // The item that starts a day shows its own divider while that is
      // still on screen; no pinned copy over it.
      final ownDividerVisible = item.widget.startsDay && y0 > -AppSpacing.s8;
      next = ownDividerVisible ? null : item.widget.label;
      break;
    }
    label.value = next;
  }

  void dispose() {
    _disposed = true;
    label.dispose();
  }
}

/// A message list item that reports its day to a [DayPinController].
class DayTrackedItem extends StatefulWidget {
  const DayTrackedItem({
    super.key,
    required this.controller,
    required this.label,
    required this.startsDay,
    required this.child,
  });

  final DayPinController controller;

  /// The label of the item's day, or null when the item has no time.
  final String? label;

  /// Whether the item starts with its day's divider.
  final bool startsDay;
  final Widget child;

  @override
  State<DayTrackedItem> createState() => _DayTrackedItemState();
}

class _DayTrackedItemState extends State<DayTrackedItem> {
  @override
  void initState() {
    super.initState();
    widget.controller._add(this);
  }

  @override
  void didUpdateWidget(DayTrackedItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._remove(this);
      widget.controller._add(this);
    }
  }

  @override
  void dispose() {
    widget.controller._remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The day pill pinned at the top of a message list while the reader is
/// inside a day whose divider has scrolled away, as in Slack.
class PinnedDayLabel extends StatelessWidget {
  const PinnedDayLabel({super.key, required this.controller});

  final DayPinController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: controller.label,
      builder: (context, label, _) => label == null
          ? const SizedBox.shrink()
          : IgnorePointer(
              child: Center(
                child: DayPill(
                  key: const Key('pinned_day_label'),
                  label: label,
                  elevated: true,
                ),
              ),
            ),
    );
  }
}
