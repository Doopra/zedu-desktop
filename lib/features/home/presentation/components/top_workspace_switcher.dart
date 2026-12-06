import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The current workspace in the app top bar: its tile and name on a raised
/// pill with a dropdown chevron. Opens a menu of every workspace to switch to.
class TopWorkspaceSwitcher extends ConsumerStatefulWidget {
  const TopWorkspaceSwitcher({super.key});

  /// The widest the name gets in the top bar before it is cut short.
  static const double maxNameWidth = 200;

  @override
  ConsumerState<TopWorkspaceSwitcher> createState() =>
      _TopWorkspaceSwitcherState();
}

class _TopWorkspaceSwitcherState extends ConsumerState<TopWorkspaceSwitcher> {
  final _controller = MenuController();
  bool _hovered = false;

  Future<void> _switchTo(Workspace workspace) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final error = await ref
        .read(workspaceProvider.notifier)
        .switchWorkspace(workspace);
    if (error != null) {
      AppToastService.showWith(
        overlay,
        type: AppToastType.error,
        message: error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = ref.watch(workspaceProvider);
    final selected = state.selectedWorkspace;
    if (selected == null) return const SizedBox.shrink();

    final itemStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: AppSpacing.s24),
      ),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? colors.primary
            : Colors.transparent,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? colors.onPrimary
            : colors.textPrimary,
      ),
      iconColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? colors.onPrimary
            : colors.textSecondary,
      ),
      textStyle: WidgetStatePropertyAll(AppTextStyles.body),
    );

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      child: Divider(height: 1, thickness: 1, color: colors.divider),
    );

    return MenuAnchor(
      controller: _controller,
      alignmentOffset: const Offset(0, AppSpacing.s4),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.background),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(4),
        shadowColor: WidgetStatePropertyAll(
          colors.textPrimary.withValues(alpha: 0.5),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: AppSpacing.s8),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(320, 0)),
        maximumSize: const WidgetStatePropertyAll(Size(320, double.infinity)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.r8),
            side: BorderSide(color: colors.divider),
          ),
        ),
      ),
      menuChildren: [
        // The current workspace, as the menu's header block.
        Padding(
          key: const Key('top_workspace_menu_current'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s24,
            vertical: AppSpacing.s8,
          ),
          child: Row(
            children: [
              WorkspaceTile(
                name: selected.name,
                size: AppSizes.avatar36,
                radius: AppRadii.r8,
              ),
              const SizedBox(width: AppSpacing.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      selected.membersLabel,
                      style: AppTextStyles.secondary.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s24,
            0,
            AppSpacing.s24,
            AppSpacing.s4,
          ),
          child: Text(
            'Switch workspace',
            style: AppTextStyles.meta.copyWith(color: colors.textSecondary),
          ),
        ),
        for (final workspace in state.workspaces)
          MenuItemButton(
            key: Key('top_workspace_item_${workspace.id}'),
            style: itemStyle,
            onPressed: () => _switchTo(workspace),
            leadingIcon: WorkspaceTile(
              name: workspace.name,
              size: AppSizes.hit28,
              radius: AppRadii.r6,
            ),
            trailingIcon: workspace.id == selected.id
                ? const Icon(Icons.check, size: AppSizes.icon20)
                : null,
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.s4),
              child: Text(
                workspace.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        divider(),
        MenuItemButton(
          key: const Key('top_workspace_add'),
          style: itemStyle.copyWith(
            minimumSize: const WidgetStatePropertyAll(Size.fromHeight(28)),
          ),
          onPressed: () => context.push(AppRouter.createOrganization),
          leadingIcon: const Icon(Icons.add, size: AppSizes.icon20),
          child: const Text('Add a new organization'),
        ),
      ],
      builder: (context, controller, _) => Semantics(
        button: true,
        label: 'Switch workspace, current: ${selected.name}',
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            key: const Key('top_workspace_switcher'),
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: AppSizes.hit28,
              padding: const EdgeInsets.only(
                left: AppSpacing.s4,
                right: AppSpacing.s4,
              ),
              decoration: BoxDecoration(
                color: colors.onPrimary.withValues(
                  alpha: _hovered || controller.isOpen ? 0.2 : 0.12,
                ),
                borderRadius: BorderRadius.circular(AppRadii.r6),
                border: Border.all(
                  color: colors.onPrimary.withValues(alpha: 0.12),
                ),
                // A slight drop below the pill lifts it off the top bar.
                boxShadow: [
                  BoxShadow(
                    color: colors.textPrimary.withValues(alpha: 0.15),
                    blurRadius: AppSpacing.s2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WorkspaceTile(
                    name: selected.name,
                    size: AppSizes.avatar20,
                    radius: AppRadii.r4,
                  ),
                  const SizedBox(width: AppSpacing.s8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: TopWorkspaceSwitcher.maxNameWidth,
                    ),
                    child: Text(
                      selected.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.secondaryStrong.copyWith(
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s4),
                  Icon(
                    Icons.keyboard_arrow_down,
                    key: const Key('top_workspace_chevron'),
                    size: AppSizes.icon16,
                    color: colors.onPrimary.withValues(alpha: 0.8),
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

/// A workspace's square tile: its first letter on the accent colour.
class WorkspaceTile extends StatelessWidget {
  const WorkspaceTile({
    super.key,
    required this.name,
    required this.size,
    required this.radius,
  });

  final String name;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        avatarInitial(name, fallback: 'W'),
        style: AppTextStyles.badge.copyWith(
          color: colors.onPrimary,
          fontSize: size * 0.5,
          height: 1,
        ),
      ),
    );
  }
}
