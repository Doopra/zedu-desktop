import 'dart:convert';
import 'dart:io';

import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// `--cli` commands for the Files page. Lists go through the providers the
/// Files screen watches, changes through the notifiers its buttons call, and
/// the rest through [filesRepositoryProvider], as the screen does.
final Map<String, CliCommandSpec> filesCliCommands = {
  'files': CliCommandSpec(
    '--files [--view all|mine|shared|trash] [--folder <folder id>] '
        '[--search <text>] [--type <category>] [--modified <range>] '
        '[--sort newest|oldest|name] [--page <n>]',
    'A page of files, as the Files tab lists them.',
    _files,
  ),
  'folders': CliCommandSpec(
    '--folders [--view all|mine|shared|trash] [--parent <folder id>] '
        '[--page <n>]',
    'A page of folders, as the Folders tab lists them.',
    _folders,
  ),
  'file-upload': CliCommandSpec(
    '--file-upload <local path> [--folder <folder id>]',
    'Upload a local file to your files; prints the new file.',
    _fileUpload,
  ),
  'file-details': CliCommandSpec(
    '--file-details <file id>',
    "A file's current details, as its Info panel loads them.",
    _fileDetails,
  ),
  'file-info': CliCommandSpec(
    '--file-info <file id>',
    "A file's info: owner, dates and the channels it was shared in.",
    _fileInfo,
  ),
  'file-preview': CliCommandSpec(
    '--file-preview <file id>',
    "Fetch a file's preview contents; prints their size (and short text).",
    _filePreview,
  ),
  'file-download': CliCommandSpec(
    '--file-download <file id> <save path>',
    'Download a file to a local path.',
    _fileDownload,
  ),
  'file-rename': CliCommandSpec(
    '--file-rename <file id> <new name>',
    'Rename a file.',
    _fileRename,
  ),
  'file-move': CliCommandSpec(
    '--file-move <file id> <folder id>',
    'Move a file into a folder.',
    _fileMove,
  ),
  'file-share': CliCommandSpec(
    '--file-share <file id> [--permission view|edit] '
        '[--access invited|anyone]',
    'Share a file with yourself only, by direct message (note to self).',
    _fileShare,
  ),
  'files-pinned': CliCommandSpec(
    '--files-pinned',
    'Ids of the files you pinned.',
    _filesPinned,
  ),
  'file-pin': CliCommandSpec('--file-pin <file id>', 'Pin a file.', _filePin),
  'file-unpin': CliCommandSpec(
    '--file-unpin <file id>',
    'Unpin a file.',
    _fileUnpin,
  ),
  'file-delete': CliCommandSpec(
    '--file-delete <file id> [--permanent]',
    'Move a file to Deleted files, or remove it for good with --permanent.',
    _fileDelete,
  ),
  'file-restore': CliCommandSpec(
    '--file-restore <file id>',
    'Restore a file from Deleted files.',
    _fileRestore,
  ),
  'folder-create': CliCommandSpec(
    '--folder-create <name> [--parent <folder id>]',
    'Create a folder; prints its id.',
    _folderCreate,
  ),
  'folder-rename': CliCommandSpec(
    '--folder-rename <folder id> <new name>',
    'Rename a folder.',
    _folderRename,
  ),
  'folder-delete': CliCommandSpec(
    '--folder-delete <folder id>',
    'Delete a folder and its contents.',
    _folderDelete,
  ),
};

const _views = {
  'all': FilesScope.all,
  'mine': FilesScope.mine,
  'shared': FilesScope.shared,
  'trash': FilesScope.trash,
};

const _sorts = {
  'newest': FilesSort.newestFirst,
  'oldest': FilesSort.oldestFirst,
  'name': FilesSort.nameAz,
};

const _permissions = {
  'view': FileSharePermission.view,
  'edit': FileSharePermission.edit,
};

const _accesses = {
  'invited': FileShareAccess.invited,
  'anyone': FileShareAccess.anyoneWithLink,
};

/// Preview text longer than this is left out of the JSON.
const _maxPreviewText = 4096;

Future<Object?> _files(CliContext context) async {
  final view = _choice(context, 'view', _views) ?? FilesScope.all;
  final folderId = _option(context, 'folder');
  final search = _option(context, 'search') ?? '';
  final category = _choice(context, 'type', {
    for (final c in FileCategory.values) c.apiValue: c,
  });
  final modified = _choice(context, 'modified', {
    for (final d in DateModifiedFilter.values) d.apiValue: d,
  });
  final sort = _choice(context, 'sort', _sorts) ?? FilesSort.newestFirst;
  final page = context.args.intOption('page', 1);
  await context.orgId();

  // Set the Files page up as a person would, then read the list it shows.
  final files = context.container.read(filesProvider.notifier)
    ..selectView(view);
  if (folderId != null) {
    files.openFolder(FileFolder(id: folderId, name: folderId));
  }
  files
    ..setCategory(category)
    ..setDateModified(modified)
    ..setSearch(search)
    ..setSort(sort)
    ..setPage(page);
  final result = await _load(context, filesListProvider.future);
  return {
    'view': view.apiMode,
    'folder_id': folderId,
    'search': search,
    'type': category?.apiValue,
    'modified': modified?.apiValue,
    'sort': _sorts.entries.firstWhere((e) => e.value == sort).key,
    'page': result.currentPage,
    'total_pages': result.totalPages,
    'files': [for (final f in result.files) _fileJson(f)],
  };
}

Future<Object?> _folders(CliContext context) async {
  final view = _choice(context, 'view', _views) ?? FilesScope.all;
  final parentId = _option(context, 'parent');
  final page = context.args.intOption('page', 1);
  await context.orgId();

  final files = context.container.read(filesProvider.notifier)
    ..selectView(view);
  if (parentId != null) {
    files.openFolder(FileFolder(id: parentId, name: parentId));
  }
  files.setFolderPage(page);
  final result = await _load(context, foldersListProvider.future);
  return {
    'view': view.apiMode,
    'parent_id': parentId,
    'page': result.currentPage,
    'total_pages': result.totalPages,
    'folders': [for (final f in result.folders) _folderJson(f)],
  };
}

/// Uploads through the repository: the Upload button's notifier reports only
/// how many files went up, not the new file.
Future<Object?> _fileUpload(CliContext context) async {
  final path = context.required(0, 'a local file path');
  final folderId = _option(context, 'folder');
  final local = File(path);
  if (!local.existsSync()) {
    throw CliError('No file at $path.', exitCode: CliExit.usage);
  }
  await context.orgId();
  // As the Upload button builds it from the file picker.
  final absolute = local.absolute.path;
  final file = XFile(absolute, name: absolute.split(RegExp(r'[\\/]')).last);
  final uploaded = await cliResult(
    context.container
        .read(filesRepositoryProvider)
        .uploadFile(file, parentId: folderId),
  );
  return {'local_bytes': local.lengthSync(), 'file': _fileJson(uploaded)};
}

Future<Object?> _fileDetails(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  await context.orgId();
  return _fileJson(await _details(context, fileId));
}

Future<Object?> _fileInfo(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  await context.orgId();
  final info = await _load(context, fileInfoProvider(fileId).future);
  return {
    'file_id': fileId,
    'owner': info.owner,
    'date_uploaded': _date(info.dateUploaded),
    'last_updated': _date(info.lastUpdated),
    'shared_in': info.sharedIn,
  };
}

/// Fetches what the preview dialog shows, for the file as its details give
/// it (the dialog gets the list's entry, which has the same fields).
Future<Object?> _filePreview(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  await context.orgId();
  final file = await _details(context, fileId);
  final kind = FilePreviewKind.of(file);
  if (kind == FilePreviewKind.none) {
    throw CliError(
      '${file.name} has no preview (type "${file.fileType}", '
      'mime "${file.mimeType}").',
    );
  }
  final bytes = await cliResult(
    context.container
        .read(filesRepositoryProvider)
        .fetchFilePreview(file, kind),
  );
  return {
    'file_id': fileId,
    'kind': kind.name,
    'bytes': bytes.length,
    if (kind == FilePreviewKind.text && bytes.length <= _maxPreviewText)
      'text': utf8.decode(bytes, allowMalformed: true),
  };
}

/// Downloads as the Download action does once the save dialog has answered.
Future<Object?> _fileDownload(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  final savePath = File(context.required(1, 'a save path')).absolute.path;
  await context.orgId();
  final file = await _details(context, fileId);
  await cliResult(
    context.container
        .read(filesRepositoryProvider)
        .downloadFile(file: file, savePath: savePath),
  );
  final saved = File(savePath);
  return {
    'file_id': fileId,
    'path': savePath,
    'bytes': saved.existsSync() ? saved.lengthSync() : 0,
    'size': file.size,
  };
}

Future<Object?> _fileRename(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  final name = context.required(1, 'the new name');
  await context.orgId();
  _check(
    await context.container
        .read(fileRenamesProvider.notifier)
        .rename(_file(fileId), name),
  );
  return {'file_id': fileId, 'name': name.trim(), 'renamed': true};
}

Future<Object?> _fileMove(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  final folderId = context.required(1, 'a folder id');
  await context.orgId();
  _check(
    await context.container
        .read(fileMovesProvider.notifier)
        .move(_file(fileId), FileFolder(id: folderId, name: folderId)),
  );
  return {'file_id': fileId, 'folder_id': folderId, 'moved': true};
}

/// Shares only with the signed-in user, so the run never messages anyone
/// else.
Future<Object?> _fileShare(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  final permission =
      _choice(context, 'permission', _permissions) ?? FileSharePermission.view;
  final access =
      _choice(context, 'access', _accesses) ?? FileShareAccess.invited;
  final me = await context.signedInUser();
  await context.orgId();
  final outcome = await context.container
      .read(fileSharesProvider.notifier)
      .share(
        _file(fileId),
        recipients: [
          OrgMember(id: me.id, username: me.username, email: me.email),
        ],
        permission: permission,
        access: access,
      );
  if (!outcome.shared) throw CliError(outcome.message);
  return {
    'file_id': fileId,
    'recipient_ids': [me.id],
    'permission': permission.apiValue,
    'access': access.apiValue,
    'complete': outcome.complete,
    'message': outcome.message,
  };
}

/// Reads the pins from the repository: the pins provider shows an empty set
/// when they fail to load, which would hide the failure here.
Future<Object?> _filesPinned(CliContext context) async {
  await context.orgId();
  final ids = await cliResult(
    context.container.read(filesRepositoryProvider).fetchPinnedFileIds(),
  );
  return {
    'file_ids': [...ids]..sort(),
  };
}

Future<Object?> _filePin(CliContext context) => _pin(context, pin: true);

Future<Object?> _fileUnpin(CliContext context) => _pin(context, pin: false);

/// Pins or unpins with the star's toggle, which flips what the pins provider
/// holds; nothing is sent when the file is already as asked.
Future<Object?> _pin(CliContext context, {required bool pin}) async {
  final fileId = context.required(0, 'a file id');
  await context.orgId();
  final subscription = context.container.listen(pinnedFilesProvider, (_, _) {});
  try {
    await _load(context, pinnedFilesProvider.future);
    final pins = context.container.read(pinnedFilesProvider.notifier);
    if (pins.isPinned(fileId) == pin) {
      return {'file_id': fileId, 'pinned': pin, 'changed': false};
    }
    _check(await pins.toggle(_file(fileId)));
    return {'file_id': fileId, 'pinned': pin, 'changed': true};
  } finally {
    subscription.close();
  }
}

Future<Object?> _fileDelete(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  final permanent = _permanent(context);
  await context.orgId();
  _check(
    await context.container
        .read(fileDeletionsProvider.notifier)
        .delete(_file(fileId), permanent: permanent),
  );
  return {'file_id': fileId, 'permanent': permanent, 'deleted': true};
}

Future<Object?> _fileRestore(CliContext context) async {
  final fileId = context.required(0, 'a file id');
  await context.orgId();
  _check(
    await context.container
        .read(fileRestoresProvider.notifier)
        .restore(_file(fileId)),
  );
  return {'file_id': fileId, 'restored': true};
}

/// Creates the folder with New Folder's notifier, inside `--parent` when
/// given. The server does not return the new folder, so its id is read back
/// from the folder list, newest first.
Future<Object?> _folderCreate(CliContext context) async {
  final name = context.required(0, 'a folder name').trim();
  final parentId = _option(context, 'parent');
  await context.orgId();

  final files = context.container.read(filesProvider.notifier)
    ..selectView(FilesScope.all);
  if (parentId != null) {
    files.openFolder(FileFolder(id: parentId, name: parentId));
  }
  _check(
    await context.container
        .read(filesActionsProvider.notifier)
        .createFolder(name),
  );

  FileFolder? created;
  var page = await _load(context, foldersListProvider.future);
  for (var next = 2; ; next++) {
    created = page.folders.where((f) => f.name == name).firstOrNull;
    if (created != null || next > page.totalPages) break;
    page = await cliResult(
      context.container
          .read(filesRepositoryProvider)
          .fetchFolders(view: FilesScope.all, parentId: parentId, page: next),
    );
  }
  return {
    'id': created?.id,
    'name': name,
    'parent_id': parentId,
    'created': true,
  };
}

Future<Object?> _folderRename(CliContext context) async {
  final folderId = context.required(0, 'a folder id');
  final name = context.required(1, 'the new name');
  await context.orgId();
  _check(
    await context.container
        .read(folderRenamesProvider.notifier)
        .rename(FileFolder(id: folderId, name: folderId), name),
  );
  return {'id': folderId, 'name': name.trim(), 'renamed': true};
}

Future<Object?> _folderDelete(CliContext context) async {
  final folderId = context.required(0, 'a folder id');
  await context.orgId();
  _check(
    await context.container
        .read(filesActionsProvider.notifier)
        .deleteFolder(FileFolder(id: folderId, name: folderId)),
  );
  return {'id': folderId, 'deleted': true};
}

/// A file known only by its id, for the notifiers that take a file. They use
/// its id for the request and its name in their messages.
WorkspaceFile _file(String id) => WorkspaceFile(id: id, name: id);

Future<WorkspaceFile> _details(CliContext context, String fileId) =>
    _load(context, fileDetailsProvider(fileId).future);

/// Reads a provider's future while listening to it, so an auto-dispose
/// provider stays alive until it answers. Server failures keep the message
/// the app would show.
Future<T> _load<T>(
  CliContext context,
  ProviderListenable<Future<T>> provider,
) async {
  final subscription = context.container.listen(provider, (_, _) {});
  try {
    return await subscription.read();
  } on ApiFailure catch (error) {
    throw CliError(_describe(error));
  } finally {
    subscription.close();
  }
}

String _describe(ApiFailure error) {
  final status = error.statusCode;
  return status == null
      ? error.friendlyMessage
      : '${error.friendlyMessage} (HTTP $status)';
}

/// Turns a notifier's error message into a failure.
void _check(String? error) {
  if (error != null) throw CliError(error);
}

/// The value of option [name], or null when it isn't given. Throws a usage
/// error when it is given empty.
String? _option(CliContext context, String name) {
  final value = context.args.options[name];
  if (value == null) return null;
  if (value.trim().isEmpty) {
    throw CliError('--$name needs a value.', exitCode: CliExit.usage);
  }
  return value.trim();
}

/// The value of option [name] looked up in [values], or null when it isn't
/// given. Throws a usage error naming the choices when it isn't one of them.
T? _choice<T>(CliContext context, String name, Map<String, T> values) {
  final raw = _option(context, name);
  if (raw == null) return null;
  final value = values[raw.toLowerCase()];
  if (value == null) {
    throw CliError(
      '--$name must be one of: ${values.keys.join(', ')}.',
      exitCode: CliExit.usage,
    );
  }
  return value;
}

/// Whether `--permanent` was given, bare or as `--permanent true`.
bool _permanent(CliContext context) {
  if (context.args.flags.contains('permanent')) return true;
  final raw = context.args.options['permanent'];
  if (raw == null) return false;
  return switch (raw.trim().toLowerCase()) {
    '' || 'true' || 'yes' || '1' => true,
    'false' || 'no' || '0' => false,
    _ => throw const CliError(
      '--permanent takes true or false.',
      exitCode: CliExit.usage,
    ),
  };
}

String? _date(DateTime? date) => date?.toUtc().toIso8601String();

Map<String, Object?> _fileJson(WorkspaceFile file) => {
  'id': file.id,
  'name': file.name,
  'file_type': file.fileType,
  'mime_type': file.mimeType,
  'size': file.size,
  'folder_id': file.folderId,
  'user_id': file.userId,
  'owner': file.owner,
  'access_type': file.accessType,
  'has_link': file.link.isNotEmpty,
  'created_at': _date(file.createdAt),
  'updated_at': _date(file.updatedAt),
};

Map<String, Object?> _folderJson(FileFolder folder) => {
  'id': folder.id,
  'name': folder.name,
  'item_count': folder.itemCount,
  'user_id': folder.userId,
  'created_at': _date(folder.createdAt),
};
