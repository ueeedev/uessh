import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uessh/core/app_providers.dart';
import 'package:uessh/features/mcp/mcp_controller.dart';
import 'package:uessh/features/security/vault_controller.dart';
import 'package:uessh/features/settings/settings_providers.dart';

/// Keep SSH and MCP prompts in order, scoped to the current desktop.
final _pending = Expando<Future<void>>();

Future<T?> showProtectedDialog<T>({
  required GlobalKey<NavigatorState> navigatorKey,
  required WidgetBuilder builder,
  bool requireMcpServer = false,
}) async {
  final navigator = navigatorKey.currentState;
  if (navigator == null || !navigator.mounted) return null;
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final server = requireMcpServer
      ? container.read(mcpControllerProvider)
      : null;
  var cancelled = false;
  bool allowed() {
    if (cancelled ||
        !navigator.mounted ||
        navigatorKey.currentState != navigator ||
        container.read(vaultControllerProvider).locked ||
        !container.read(vaultProvider).isUnlocked) {
      return false;
    }
    if (server == null) return true;
    final current = container.read(mcpControllerProvider);
    final settings = container.read(settingsProvider);
    return settings.mcpEnabled &&
        settings.mcpPort == server.port &&
        server.running &&
        server.token != null &&
        current.running &&
        current.token == server.token &&
        current.port == server.port;
  }

  if (!allowed()) return null;
  DialogRoute<T>? active;
  void cancel() {
    cancelled = true;
    final route = active;
    // Another route may be above this dialog. Never pop an unrelated sheet.
    if (route != null && route.isActive) navigator.removeRoute(route);
  }

  // Listen from enqueue time so even a quick lock/unlock invalidates the
  // whole queue. A server restart also revokes its outstanding approvals.
  final vault = container.listen(vaultControllerProvider, (_, next) {
    if (next.locked) cancel();
  });
  final mcp = server == null
      ? null
      : container.listen(mcpControllerProvider, (_, _) {
          if (!allowed()) cancel();
        });
  final settings = server == null
      ? null
      : container.listen(settingsProvider, (_, _) {
          if (!allowed()) cancel();
        });
  final previous = _pending[navigator];
  final done = Completer<void>();
  _pending[navigator] = done.future;
  try {
    if (previous != null) await previous;
    if (!navigator.mounted || !allowed()) return null;
    final route = DialogRoute<T>(
      context: navigator.context,
      builder: builder,
      barrierDismissible: false,
    );
    active = route;
    // A navigator torn down with its desktop disposes the route without
    // necessarily popping it.
    final answer = await Future.any([
      navigator.push<T>(route),
      route.completed,
    ]);
    return allowed() ? answer : null;
  } finally {
    vault.close();
    mcp?.close();
    settings?.close();
    if (_pending[navigator] == done.future) _pending[navigator] = null;
    done.complete();
  }
}
