import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:uessh/l10n/l10n.dart';
import 'package:uessh/features/snippets/snippet_editor_tabs.dart';

bool _askingCloseEditor = false;

/// Closes [tab], prompting for confirmation first when it has unsaved edits.
Future<void> requestCloseSnippetEditor(
  BuildContext context,
  WidgetRef ref,
  SnippetEditorTab tab,
) async {
  if (!tab.dirty) {
    ref.read(snippetEditorsProvider.notifier).close(tab.id);
    return;
  }
  if (_askingCloseEditor) return;
  _askingCloseEditor = true;
  try {
    final l = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.edit_off_outlined),
        title: Text(l.discardChangesTitle),
        content: Text(l.discardChangesBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.discardChanges),
          ),
        ],
      ),
    );
    if (discard == true) {
      ref.read(snippetEditorsProvider.notifier).close(tab.id);
    }
  } finally {
    _askingCloseEditor = false;
  }
}
