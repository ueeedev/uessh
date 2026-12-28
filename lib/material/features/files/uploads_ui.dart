import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:uessh/l10n/l10n.dart';
import '../../widgets/toasts.dart';
import 'package:uessh/features/terminal/terminal_session.dart';
import 'package:uessh/features/files/uploads.dart';

/// Uploads [sources] to [targetDir], asking first about names that
/// already exist there.
Future<void> uploadTo(
  BuildContext context,
  WidgetRef ref,
  TerminalSession session,
  String targetDir,
  List<UploadSource> sources,
) async {
  if (sources.isEmpty) return;
  final l = context.l10n;
  if (session.status != SessionStatus.connected) {
    showToast(l.uploadNotConnected, kind: ToastKind.error);
    return;
  }
  var skip = <String>{};
  try {
    final existing = {
      for (final e in await (await session.remoteFs()).list(targetDir)) e.name,
    };
    final clash = [
      for (final s in sources)
        if (existing.contains(s.name)) s.name,
    ];
    if (clash.isNotEmpty && context.mounted) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.file_copy_outlined),
          title: Text(l.overwriteTitle),
          content: Text(l.overwriteBody(targetDir, clash.join('、'))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.cancel),
            ),
            TextButton(
              key: const ValueKey('overwrite-skip'),
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.overwriteSkip),
            ),
            FilledButton(
              key: const ValueKey('overwrite-replace'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.overwriteReplace),
            ),
          ],
        ),
      );
      if (replace == null) return;
      if (!replace) skip = clash.toSet();
    }
  } catch (_) {
    // Can't list the folder: the upload itself will tell.
  }
  final job = await ref
      .read(uploadsProvider.notifier)
      .upload(
        session: session,
        targetDir: targetDir,
        sources: sources,
        skip: skip,
      );
  if (job.state == UploadState.done && job.totalFiles > 0) {
    showToast(l.uploadDone(job.totalFiles, targetDir), kind: ToastKind.success);
  }
}

/// Asks for files (any number) and uploads them to [targetDir].
Future<void> pickAndUpload(
  BuildContext context,
  WidgetRef ref,
  TerminalSession session,
  String targetDir,
) async {
  final picked = await openFiles();
  if (picked.isEmpty || !context.mounted) return;
  await uploadTo(context, ref, session, targetDir, [
    for (final f in picked) UploadSource(f.path),
  ]);
}

/// Dropped items as upload sources.
List<UploadSource> dropSources(List<DropItem> items) => [
  for (final i in items) UploadSource(i.path, bookmark: i.extraAppleBookmark),
];

/// Progress of running uploads, as a small card (and failures, briefly).
class UploadProgressCard extends ConsumerWidget {
  const UploadProgressCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(uploadsProvider);
    if (jobs.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: const ValueKey('upload-progress'),
      elevation: 3,
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 320,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final j in jobs)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        switch (j.state) {
                          UploadState.running => Icons.upload,
                          UploadState.done => Icons.check_circle,
                          UploadState.failed => Icons.error_outline,
                        },
                        size: 18,
                        color: j.state == UploadState.failed
                            ? scheme.error
                            : scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              j.state == UploadState.failed
                                  ? l.uploadFailed(j.error ?? '')
                                  : l.uploadProgress(j.targetDir),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium,
                            ),
                            const SizedBox(height: 4),
                            if (j.state != UploadState.failed)
                              LinearProgressIndicator(
                                value: j.progress,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                l.uploadCount(j.doneFiles, j.totalFiles),
                                '${(j.progress * 100).round()}%',
                                if (j.state == UploadState.running &&
                                    j.current.isNotEmpty)
                                  j.current,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (j.state != UploadState.running)
                        IconButton(
                          iconSize: 16,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              ref.read(uploadsProvider.notifier).dismiss(j.id),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Covers a drop target while files are dragged over it: where they go.
class DropOverlay extends StatelessWidget {
  const DropOverlay({super.key, required this.label, this.radius = 16});

  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return IgnorePointer(
      child: Container(
        key: const ValueKey('drop-overlay'),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.14),
          border: Border.all(color: scheme.primary, width: 2),
          borderRadius: BorderRadius.circular(radius),
        ),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.upload, size: 18, color: scheme.onPrimaryContainer),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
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
