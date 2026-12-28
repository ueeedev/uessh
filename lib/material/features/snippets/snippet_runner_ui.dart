import 'dart:io';

import 'package:flutter/material.dart';

import 'package:uessh/l10n/l10n.dart';
import '../../theme/terminal_theme.dart';
import 'package:uessh/features/terminal/terminal_session.dart';
import 'package:uessh/features/snippets/snippet.dart';
import 'package:uessh/features/snippets/snippet_runner.dart';

/// Resolves any `{{var}}` placeholders in [snippet] via a dialog, then either
/// executes it or inserts it into [session].
Future<bool> runOrInsertSnippet(
  BuildContext context, {
  required Snippet snippet,
  required TerminalSession session,
  required bool execute,
}) async {
  if (session.status != SessionStatus.connected) return false;
  var content = snippet.content;
  final placeholders = snippet.placeholders;
  if (placeholders.isNotEmpty) {
    final values = await _askPlaceholderValues(context, snippet, placeholders);
    if (values == null) return false;
    content = renderSnippetTemplate(content, values);
  }
  final windowsPs = session.isLocal && Platform.isWindows;
  final payload = execute
      ? buildSnippetExecutionInput(
          language: snippet.language,
          content: content,
          windowsPowerShell: windowsPs,
        )
      : buildSnippetInsertInput(
          language: snippet.language,
          content: content,
          windowsPowerShell: windowsPs,
        );
  if (payload.isEmpty) return false;
  if (execute) {
    session.sendInput(payload);
    session.onCommandEntered?.call();
  } else {
    session.terminal.paste(payload);
  }
  return true;
}

Future<Map<String, String>?> _askPlaceholderValues(
  BuildContext context,
  Snippet snippet,
  List<String> placeholders,
) => showDialog<Map<String, String>>(
  context: context,
  builder: (_) =>
      _SnippetVarsDialog(snippetName: snippet.name, placeholders: placeholders),
);

class _SnippetVarsDialog extends StatefulWidget {
  const _SnippetVarsDialog({
    required this.snippetName,
    required this.placeholders,
  });

  final String snippetName;
  final List<String> placeholders;

  @override
  State<_SnippetVarsDialog> createState() => _SnippetVarsDialogState();
}

class _SnippetVarsDialogState extends State<_SnippetVarsDialog> {
  late final Map<String, TextEditingController> _controllers = {
    for (final name in widget.placeholders) name: TextEditingController(),
  };

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    Navigator.of(context)
        .pop({for (final e in _controllers.entries) e.key: e.value.text});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      key: const ValueKey('snippet-vars-dialog'),
      title: Text(l.snippetFillVarsTitle(widget.snippetName)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.placeholders.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                TextField(
                  key: ValueKey('snippet-var-${widget.placeholders[i]}'),
                  controller: _controllers[widget.placeholders[i]],
                  autofocus: i == 0,
                  style: TextStyle(
                    fontFamily: monoFontFamily,
                    fontFamilyFallback: monoFontFallback,
                  ),
                  decoration: InputDecoration(
                    labelText: widget.placeholders[i],
                    border: const OutlineInputBorder(),
                  ),
                  textInputAction: i == widget.placeholders.length - 1
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: i == widget.placeholders.length - 1
                      ? (_) => _submit()
                      : null,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const ValueKey('snippet-vars-submit'),
          onPressed: _submit,
          child: Text(l.snippetRun),
        ),
      ],
    );
  }
}
