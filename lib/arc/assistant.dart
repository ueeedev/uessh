part of 'bridge.dart';

/// Interactive approvals are serialized even when multiple MCP clients ask
/// concurrently. No secret fields are included in the host change summary.
Future<void> _approvalTail = Future<void>.value();

extension AssistantBridge on ArcBridge {
  Future<bool> assistantApprove(McpApprovalRequest request) {
    final result = _approvalTail
        .then((_) async {
          if (!ref.read(vaultProvider).isUnlocked) return false;
          final Json data = switch (request) {
            McpCommandApproval r => {
              'type': 'command',
              'host': r.hostLabel,
              'command': visibleCommand(r.command),
              'hidden': hasHiddenCharacters(r.command),
              'purpose': r.purpose,
              'readOnly': r.readOnly,
            },
            McpOpenSessionApproval r => {'type': 'open', 'host': r.hostLabel},
            McpReadTerminalApproval r => {
              'type': 'read',
              'host': r.hostLabel,
              'lines': r.lines,
            },
            McpHostMutationApproval r => {
              'type': r.isUpdate ? 'update' : 'add',
              'host': r.hostLabel,
              'target': r.target,
              'purpose': r.purpose,
              'auth': r.authMethod.name,
              'group': r.groupName,
              'fields': [for (final field in r.changedFields) field.name],
              'credentials': r.updatesCredentials,
              'clear': r.clearsCredentials,
            },
          };
          final server = ref.read(mcpControllerProvider);
          final approved = await ask('assistant.mcp', data);
          final current = ref.read(mcpControllerProvider);
          return approved == true &&
              ref.read(vaultProvider).isUnlocked &&
              current.running &&
              current.token == server.token &&
              current.port == server.port;
        })
        .catchError((Object _) => false);
    _approvalTail = result.then<void>((_) {});
    return result;
  }

  Json assistantState() {
    if (!ref.read(vaultProvider).isUnlocked) return {};
    final settings = ref.read(settingsProvider);
    final mcp = ref.read(mcpControllerProvider);
    final editors = ref.read(snippetEditorsProvider);
    final snippets = ref.read(snippetsProvider);
    final session = ref.read(sessionsProvider).active;
    final config = ref.read(aiConfigProvider).value ?? const AiConfig();
    final chat = session == null ? null : ref.read(aiChatProvider(session.id));
    return {
      'mcp': {
        'running': mcp.running,
        'enabled': settings.mcpEnabled,
        'port': settings.mcpPort,
        'mode': settings.mcpApprovalMode.name,
        'endpoint': mcp.endpointUrl,
        'sse': mcp.sseUrl,
        'error': mcp.error,
        'hasToken': mcp.token != null,
      },
      'providers': [
        for (final p in config.providers)
          {
            ...p.toJson(),
            'label': p.displayName,
            'defaultUrl': p.vendor.baseUrl,
            'keyUrl': p.vendor.keyUrl,
            'protocol': p.effectiveProtocol.name,
            'ready': config.configured.contains(p.id),
          },
      ],
      'mode': config.toolMode.name,
      'selected': config.selected?.model,
      'providerId': config.selected?.providerId,
      'sessionId': session?.id,
      'connected': session?.status == SessionStatus.connected,
      'host': session?.host.displayName,
      'hostId': session?.host.id,
      if (chat != null) ...{
        'busy': chat.busy,
        'attach': chat.attachTerminal,
        'conversation': ref
            .read(aiChatProvider(session!.id).notifier)
            .conversationId,
        'messages': [
          for (final message in chat.messages)
            {
              ...message.toJson(),
              'streaming': message.streaming,
              // The persisted format changes pending tools to denied. Keep
              // the live state here so approval cards remain interactive.
              'tools': [
                for (final tool in message.tools)
                  {
                    ...tool.toJson(),
                    'state': tool.state.name,
                    'command': visibleCommand(tool.command),
                    'hidden': hasHiddenCharacters(tool.command),
                  },
              ],
            },
        ],
      },
      'history': [
        for (final c
            in ref.read(aiHistoryProvider).value ??
                const <AiConversationInfo>[])
          c.toJson(),
      ],
      'snippetsLoading': snippets.isLoading,
      'snippetsError': snippets.hasError,
      'snippets': [
        for (final snippet in snippets.value ?? const <Snippet>[])
          {...snippet.toJson(), 'vars': snippet.placeholders},
      ],
      'editors': [
        for (final tab in editors.tabs)
          {
            'id': tab.id,
            'title': tab.displayFileName('untitled'),
            'dirty': tab.dirty,
            'snippetId': tab.snippetId,
          },
      ],
      'editorId': editors.activeTab?.id,
    };
  }

  TerminalSession _assistantSession(Json args) {
    final session = ref.read(sessionsProvider).session(args['sessionId']);
    if (session == null) throw StateError('Session closed');
    return session;
  }

  Future<void> _pasteAssistant(TerminalSession session, String code) async {
    final lines = code.split(RegExp(r'\r\n|\r|\n')).length;
    final hidden = hasHiddenCharacters(code.replaceAll('\r', ''));
    if ((lines > 1 && !session.terminal.bracketedPasteMode) || hidden) {
      if (await ask('assistant.paste', {
            'host': session.host.displayName,
            'command': visibleCommand(code.replaceAll('\r', '\n')),
            'hidden': hidden,
            'lines': lines,
          }) !=
          true) {
        return;
      }
    }
    if (session.status == SessionStatus.connected &&
        ref.read(vaultProvider).isUnlocked) {
      session.terminal.paste(code);
      ref.read(sessionsProvider.notifier).activate(session.id);
    }
  }

  Future<dynamic> assistantCall(String method, Json args) async {
    if (!ref.read(vaultProvider).isUnlocked) throw StateError('Vault locked');
    final id = args['id'] as String? ?? '';
    final ai = ref.read(aiConfigProvider.notifier);
    final editors = ref.read(snippetEditorsProvider.notifier);
    switch (method) {
      case 'assistant.models':
        if (args['refresh'] == true) ref.invalidate(aiModelsProvider(id));
        return ref.read(aiModelsProvider(id).future);
      case 'assistant.select':
        await ai.select((providerId: id, model: args['model'] as String));
      case 'assistant.aiMode':
        await ai.setToolMode(AiToolMode.values.byName(args['mode']));
      case 'assistant.testProvider':
      case 'assistant.saveProvider':
        final config = await ref.read(aiConfigProvider.future);
        final p = id.isEmpty ? AiProvider.newCustom() : config.byId(id);
        if (p == null) throw StateError('Unknown provider');
        final edited = p.copyWith(
          name: (args['name'] as String).trim(),
          baseUrl: (args['baseUrl'] as String).trim(),
          protocol: p.isCustom
              ? AiProtocol.values.byName(args['protocol'])
              : null,
          extraModels: (args['models'] as String)
              .split(RegExp(r'[,，\s]+'))
              .where((m) => m.isNotEmpty)
              .toSet()
              .toList(),
        );
        final uri = Uri.tryParse(edited.effectiveBaseUrl);
        if (uri == null || !isAllowedApiUrl(uri) || uri.userInfo.isNotEmpty) {
          throw ArgumentError('Use HTTPS or a local HTTP endpoint');
        }
        final key = (args['key'] as String).trim();
        final credential = key.isEmpty ? ai.apiKey(id) : key;
        if (credential == null || credential.isEmpty) {
          throw ArgumentError('API key required');
        }
        if (method == 'assistant.testProvider') {
          return ref.read(aiClientProvider).listModels(edited, credential);
        }
        await ai.saveProvider(edited, apiKey: key.isEmpty ? null : key);
        ref.invalidate(aiModelsProvider(edited.id));
      case 'assistant.removeProvider':
        await ai.removeProvider(id);
        ref.invalidate(aiModelsProvider(id));
      case 'assistant.deleteChat':
        await ref.read(aiHistoryProvider.notifier).delete(id);
      case 'assistant.clearHistory':
        await ref.read(aiHistoryProvider.notifier).clear();
      case 'assistant.openUrl':
        final uri = Uri.parse(args['url']);
        if ((uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty) {
          await openInBrowser(uri.toString());
        }
      case 'assistant.copy':
        await Clipboard.setData(ClipboardData(text: args['text']));
      case 'assistant.chat':
        final session = _assistantSession(args);
        final chat = ref.read(aiChatProvider(session.id).notifier);
        switch (args['action']) {
          case 'approve':
            chat.approve(id);
          case 'deny':
            chat.deny(id);
          case 'stop':
            chat.stop();
          case 'new':
            chat.clear();
          case 'open':
            return chat.open(id);
          case 'attach':
            chat.setAttachTerminal(args['on'] == true);
          case 'paste':
            await _pasteAssistant(session, args['text']);
          case 'send':
            // The streamed response (including pauses for approvals) is
            // delivered by aiChatProvider. Don't hold a native call open.
            unawaited(
              chat.send(
                args['text'],
                model: (
                  providerId: args['providerId'] as String,
                  model: args['model'] as String,
                ),
                session: session,
              ),
            );
          default:
            throw ArgumentError('Unknown chat action');
        }
      case 'assistant.mcpSettings':
        final port = args['port'] as int?;
        if (port != null &&
            (port < AppSettings.minMcpPort || port > AppSettings.maxMcpPort)) {
          throw RangeError('Port must be between 1024 and 65535');
        }
        ref
            .read(settingsProvider.notifier)
            .update(
              (s) => s.copyWith(
                mcpEnabled: args['enabled'],
                mcpPort: port,
                mcpApprovalMode: args['mode'] == null
                    ? null
                    : McpApprovalMode.values.byName(args['mode']),
              ),
            );
      case 'assistant.resetToken':
        await ref.read(mcpControllerProvider.notifier).regenerateToken();
      case 'assistant.token':
      case 'assistant.copyToken':
      case 'assistant.copyConfig':
        final mcp = ref.read(mcpControllerProvider);
        final token = mcp.token;
        if (token == null) throw StateError('Token unavailable');
        if (method == 'assistant.token') return token;
        final text = method == 'assistant.copyConfig'
            ? McpServer.clientConfigJson(port: mcp.port, token: token)
            : token;
        await Clipboard.setData(ClipboardData(text: text));
      case 'assistant.retrySnippets':
        ref.invalidate(snippetsProvider);
      case 'assistant.editorOpen':
        final available = await ref.read(snippetsProvider.future);
        final snippet = id.isEmpty
            ? null
            : available.firstWhere((s) => s.id == id);
        editors.open(snippet: snippet);
      case 'assistant.editorActivate':
        editors.activate(id);
      case 'assistant.editorMeta':
        editors.updateMeta(
          id,
          name: args['name'],
          language: SnippetLanguage.values.byName(args['language']),
          dirty: args['dirty'],
        );
      case 'assistant.editorClose':
        final tab = ref.read(snippetEditorsProvider).tabById(id);
        if (tab == null) return false;
        if (tab.dirty &&
            await ask('assistant.discard', {
                  'file': tab.displayFileName('untitled'),
                }) !=
                true) {
          return false;
        }
        editors.close(id);
        return true;
      case 'assistant.import':
        final file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: 'Scripts',
              extensions: [
                'sh',
                'bash',
                'zsh',
                'py',
                'ps1',
                'js',
                'mjs',
                'txt',
              ],
            ),
          ],
        );
        if (file == null) return null;
        return {
          'content': await file.readAsString(),
          'language': SnippetLanguage.fromFileName(file.name).name,
          'name': file.name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
        };
      case 'assistant.saveSnippet':
        final tab = ref.read(snippetEditorsProvider).tabById(id);
        if (tab == null) throw StateError('Editor closed');
        await ref.read(snippetsProvider.future);
        final snippet = Snippet(
          id: tab.snippetId ?? Snippet.newId(),
          name: (args['name'] as String).trim(),
          language: SnippetLanguage.values.byName(args['language']),
          group: (args['group'] as String).trim(),
          description: (args['description'] as String).trim(),
          content: args['content'],
        );
        if (snippet.name.isEmpty || snippet.content.trim().isEmpty) {
          throw ArgumentError('Snippet name and code are required');
        }
        await ref.read(snippetsProvider.notifier).save(snippet);
        editors.close(id);
      case 'assistant.deleteSnippet':
        await ref.read(snippetsProvider.future);
        await ref.read(snippetsProvider.notifier).remove(id);
        for (final tab in ref.read(snippetEditorsProvider).tabs) {
          if (tab.snippetId == id) editors.close(tab.id);
        }
      case 'assistant.runSnippet':
        final session = _assistantSession(args);
        final snippet = (await ref.read(snippetsProvider.future))
            .firstWhere((s) => s.id == id);
        if (session.status != SessionStatus.connected) {
          throw StateError('Session disconnected');
        }
        final content = renderSnippetTemplate(
          snippet.content,
          Map<String, String>.from(args['values'] as Map),
        );
        final windows = session.isLocal && Platform.isWindows;
        if (args['execute'] == true) {
          final input = buildSnippetExecutionInput(
            language: snippet.language,
            content: content,
            windowsPowerShell: windows,
          );
          ref.read(sessionsProvider.notifier).activate(session.id);
          session.sendInput(input);
          session.onCommandEntered?.call();
        } else {
          await _pasteAssistant(
            session,
            buildSnippetInsertInput(
              language: snippet.language,
              content: content,
              windowsPowerShell: windows,
            ),
          );
        }
      default:
        throw ArgumentError('Unknown assistant method');
    }
    return null;
  }
}
