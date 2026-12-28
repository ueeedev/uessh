import 'package:flutter/material.dart';
import 'package:uessh/features/ai/command_safety.dart'
    show hasHiddenCharacters, visibleCommand;
import 'package:uessh/features/hosts/host.dart' show AuthMethod;
import 'package:uessh/features/mcp/mcp_tools.dart';
import 'package:uessh/l10n/l10n.dart';

import '../../navigator.dart';
import '../../theme/terminal_theme.dart';
import '../security/protected_dialog.dart';

/// Production MCP callback. Only the server that asked can use the answer.
Future<bool> approveMaterialMcpRequest(McpApprovalRequest request) =>
    showMcpApprovalDialog(request, requireMcpServer: true);

/// Standalone presentation can also be exercised without a live MCP server.
Future<bool> showMcpApprovalDialog(
  McpApprovalRequest request, {
  bool requireMcpServer = false,
}) async {
  try {
    return await showProtectedDialog<bool>(
          navigatorKey: rootNavigatorKey,
          requireMcpServer: requireMcpServer,
          builder: (_) => _McpApprovalDialog(request: request),
        ) ??
        false;
  } catch (_) {
    return false;
  }
}

String _hostFieldLabel(AppLocalizations l, McpHostField field) =>
    switch (field) {
      McpHostField.label => l.fieldName,
      McpHostField.address => l.fieldAddress,
      McpHostField.port => l.fieldPort,
      McpHostField.username => l.fieldUsername,
      McpHostField.authMethod => l.authMethod,
      McpHostField.group => l.group,
      McpHostField.keyId => l.keyToUse,
      McpHostField.password => l.authPassword,
      McpHostField.privateKey => l.authKey,
      McpHostField.passphrase => l.fieldPassphrase,
    };

class _McpApprovalDialog extends StatelessWidget {
  const _McpApprovalDialog({required this.request});

  final McpApprovalRequest request;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final String title;
    final List<Widget> body;
    final bool destructive;

    switch (request) {
      case McpCommandApproval(
        :final command,
        :final hostLabel,
        :final readOnly,
        :final purpose,
      ):
        title = l.mcpApproveTitle;
        destructive = !readOnly;
        final hidden = hasHiddenCharacters(command);
        body = [
          Text(
            l.aiToolOnHost(hostLabel),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (purpose.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              l.mcpApprovePurpose(purpose.trim()),
              style: theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              visibleCommand(command),
              style: TextStyle(
                fontFamily: monoFontFamily,
                fontFamilyFallback: monoFontFallback,
                fontSize: 13,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (hidden) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.aiToolHiddenChars,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ];
      case McpReadTerminalApproval(:final hostLabel, :final lines):
        title = l.mcpApproveReadTitle;
        destructive = false;
        body = [
          Text(
            l.aiToolOnHost(hostLabel),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(l.mcpApproveReadBody(lines), style: theme.textTheme.bodyMedium),
        ];
      case McpOpenSessionApproval(:final hostLabel):
        title = l.mcpApproveOpenTitle;
        destructive = false;
        body = [
          Text(
            l.mcpApproveOpenBody(hostLabel),
            style: theme.textTheme.bodyMedium,
          ),
        ];
      case McpHostMutationApproval(
        :final isUpdate,
        :final hostLabel,
        :final target,
        :final authMethod,
        :final groupName,
        :final changedFields,
        :final updatesCredentials,
        :final clearsCredentials,
        :final purpose,
      ):
        title = isUpdate
            ? l.mcpApproveUpdateHostTitle
            : l.mcpApproveAddHostTitle;
        destructive = false;
        final authLabel = authMethod == AuthMethod.key
            ? l.authKey
            : l.authPassword;
        body = [
          if (purpose.trim().isNotEmpty) ...[
            Text(
              l.mcpApprovePurpose(purpose.trim()),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hostLabel,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  target,
                  style: TextStyle(
                    fontFamily: monoFontFamily,
                    fontFamilyFallback: monoFontFallback,
                    fontSize: 13,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  groupName != null && groupName.isNotEmpty
                      ? '${l.authMethod}: $authLabel · ${l.group}: $groupName'
                      : '${l.authMethod}: $authLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isUpdate && changedFields.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              l.mcpApproveHostChanges,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final field in changedFields)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _hostFieldLabel(l, field),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (updatesCredentials) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 16, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.mcpApproveCredentialsIncluded,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (clearsCredentials) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_open_outlined, size: 16, color: scheme.error),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l.mcpApproveCredentialsCleared,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ];
    }

    return AlertDialog(
      key: const ValueKey('mcp-approval-dialog'),
      icon: Icon(
        destructive ? Icons.warning_amber_rounded : Icons.hub_outlined,
        color: destructive ? scheme.error : scheme.primary,
      ),
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: body,
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('mcp-approve-deny'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.mcpApproveDeny),
        ),
        FilledButton(
          key: const ValueKey('mcp-approve-allow'),
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l.mcpApproveAllow),
        ),
      ],
    );
  }
}
