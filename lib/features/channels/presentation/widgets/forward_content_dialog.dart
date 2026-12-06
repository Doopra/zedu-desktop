import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

typedef _Destination = ({String id, String label, bool isChannel});

class ForwardContentDialog extends ConsumerStatefulWidget {
  const ForwardContentDialog({
    super.key,
    required this.workspaceId,
    required this.sourceChannelId,
    required this.message,
    this.attachment,
  });

  final String workspaceId;
  final String sourceChannelId;
  final ChannelMessage message;
  final Map<dynamic, dynamic>? attachment;

  @override
  ConsumerState<ForwardContentDialog> createState() =>
      _ForwardContentDialogState();
}

class _ForwardContentDialogState extends ConsumerState<ForwardContentDialog> {
  _Destination? _selected;
  bool _sending = false;
  String? _error;

  Future<void> _forward(_Destination destination) async {
    if (_sending ||
        ref.read(currentOrgIdProvider) != widget.workspaceId ||
        widget.workspaceId.isEmpty) {
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });

    final repository = ref.read(dmRepositoryProvider);
    final attachment = widget.attachment;
    try {
      if (attachment != null) {
        await repository.forwardAttachment(
          destinationId: destination.id,
          attachment: attachment,
          isChannel: destination.isChannel,
        );
      } else {
        final message = widget.message;
        await repository.forwardMessage(
          sourceChannelId: widget.sourceChannelId,
          destinationId: destination.id,
          threadId: (message.threadId ?? message.id)!,
          content: message.rawContent,
          media: message.media,
          mentions: message.mentions,
        );
      }
      if (!mounted) return;
      if (ref.read(currentOrgIdProvider) == widget.workspaceId) {
        if (destination.isChannel) {
          ref.invalidate(channelHistoryProvider(destination.id));
        } else {
          ref.invalidate(dmListProvider);
        }
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              attachment == null ? 'Message forwarded' : 'File forwarded',
            ),
          ),
        );
      }
      Navigator.of(context).pop();
    } on ApiFailure {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Could not forward this content. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sameWorkspace =
        ref.watch(currentOrgIdProvider) == widget.workspaceId &&
        widget.workspaceId.isNotEmpty;
    final channels = ref.watch(channelProvider);
    final conversations = ref.watch(dmListProvider);
    final destinations = <_Destination>{
      if (sameWorkspace && !channels.isLoading)
        for (final channel in channels.asData?.value ?? const <Channel>[])
          if (channel.id.isNotEmpty && !channel.archived)
            (id: channel.id, label: '#${channel.name}', isChannel: true),
      if (sameWorkspace && !conversations.isLoading)
        for (final dm
            in conversations.asData?.value ?? const <DmConversation>[])
          if (dm.channelId.isNotEmpty)
            (id: dm.channelId, label: dm.displayName, isChannel: false),
    };
    final selected = destinations.contains(_selected) ? _selected : null;

    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        title: Text(
          widget.attachment == null ? 'Forward message' : 'Forward file',
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!sameWorkspace)
                const Text(
                  'Return to the original workspace to forward this content.',
                )
              else ...[
                if (channels.isLoading || conversations.isLoading)
                  const LinearProgressIndicator(),
                if (channels.hasError || conversations.hasError)
                  TextButton(
                    onPressed: _sending
                        ? null
                        : () {
                            if (channels.hasError) {
                              ref.invalidate(channelProvider);
                            }
                            if (conversations.hasError) {
                              ref.invalidate(dmListProvider);
                            }
                          },
                    child: const Text('Retry loading conversations'),
                  ),
                if (destinations.isNotEmpty)
                  DropdownButton<_Destination>(
                    isExpanded: true,
                    value: selected,
                    hint: const Text('Choose a conversation'),
                    onChanged: _sending
                        ? null
                        : (destination) =>
                              setState(() => _selected = destination),
                    items: [
                      for (final destination in destinations)
                        DropdownMenuItem(
                          value: destination,
                          child: Text(
                            destination.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  )
                else if (!channels.isLoading &&
                    !conversations.isLoading &&
                    !channels.hasError &&
                    !conversations.hasError)
                  const Text('No conversations available.'),
              ],
              if (_error case final error?)
                Text(error, style: TextStyle(color: context.colors.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: selected == null || _sending
                ? null
                : () => _forward(selected),
            child: Text(_sending ? 'Forwarding…' : 'Forward'),
          ),
        ],
      ),
    );
  }
}
