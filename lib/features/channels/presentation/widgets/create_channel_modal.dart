import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class CreateChannelModal extends ConsumerStatefulWidget {
  const CreateChannelModal({super.key});

  @override
  ConsumerState<CreateChannelModal> createState() => _CreateChannelModalState();
}

class _CreateChannelModalState extends ConsumerState<CreateChannelModal> {
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  final _topicController = TextEditingController();
  bool _isPrivate = false;
  // Kept in the dialog, not in the channel list state, so an old error never
  // shows when the dialog is opened again.
  bool _isCreating = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _createChannel() async {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Channel name is required');
      return;
    }
    // A second tap before the screen rebuilds must not start a second create.
    if (_isCreating) return;
    setState(() {
      _isCreating = true;
      _errorMessage = null;
    });

    final result = await ref
        .read(channelProvider.notifier)
        .createChannel(
          name: _nameController.text.trim(),
          description: _descController.text.trim(),
          topic: _topicController.text.trim(),
          isPrivate: _isPrivate,
        );
    if (!mounted) return;
    switch (result) {
      case Success<Channel>(value: final channel):
        // Open the new channel rather than leaving the old chat on screen
        // (Ziki #3048).
        ref
            .read(activeChatProvider.notifier)
            .selectChannel(channel.name, channelId: channel.id);
        final overlay = Overlay.of(context, rootOverlay: true);
        Navigator.of(context).pop();
        AppToastService.showWith(
          overlay,
          type: AppToastType.success,
          message: 'Channel created',
        );
      case Failure<Channel>(:final error):
        const fallback = 'Could not create the channel. Please try again.';
        // An empty server message would leave the dialog silent.
        final message = error.friendlyMessage.trim();
        setState(() {
          _isCreating = false;
          _errorMessage = switch (error.kind) {
            ApiFailureKind.unknown || ApiFailureKind.parsing => fallback,
            _ => message.isEmpty ? fallback : message,
          };
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.textTheme;
    final isLoading = _isCreating;
    final errorMessage = _errorMessage;

    return Dialog(
      backgroundColor: colors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      // A smaller margin than the default 40px, so the dialog still fits a
      // narrow window; its content scrolls when the window is short.
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 400,
        child: ListView(
          shrinkWrap: true,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Create a channel',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Channels are where your team communicates. They’re best when organized around a topic — #marketing, for example.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Name',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              // Ready to type on open, and Enter creates the channel.
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_isCreating) _createChannel();
              },
              onChanged: (_) {
                if (_errorMessage != null) {
                  setState(() => _errorMessage = null);
                }
              },
              decoration: InputDecoration(
                hintText: 'e.g. plan-budget',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 16),
            Text(
              'Description (optional)',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descController,
              decoration: InputDecoration(
                hintText: 'Describe what this channel is for',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 16),
            Text(
              'Topic (optional)',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _topicController,
              decoration: InputDecoration(
                hintText: 'e.g. Weekly project updates',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Make private',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        'When a channel is set to private, it can only be viewed or joined by invitation.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _isPrivate,
                  activeThumbColor: colors.primary,
                  onChanged: (val) => setState(() => _isPrivate = val),
                ),
              ],
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: 16),
              Text(
                errorMessage,
                style: textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 32),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 16,
              overflowSpacing: 8,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: isLoading ? null : _createChannel,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Create',
                          style: textTheme.bodyMedium?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
