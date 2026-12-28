import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/arc/bridge.dart';
import 'package:uessh/core/json_file.dart';
import 'package:uessh/features/ai/ai_chat.dart';
import 'package:uessh/features/ai/ai_client.dart';
import 'package:uessh/features/ai/ai_config.dart';
import 'package:uessh/features/ai/ai_history.dart';
import 'package:uessh/features/hosts/host.dart';
import 'package:uessh/features/hosts/host_repository.dart';
import 'package:uessh/features/mcp/mcp_controller.dart';
import 'package:uessh/features/mcp/mcp_tools.dart';
import 'package:uessh/features/snippets/snippets_providers.dart';
import 'package:uessh/features/terminal/known_hosts.dart';
import 'package:uessh/features/terminal/sessions_providers.dart';
import 'package:uessh/features/terminal/terminal_session.dart';

import 'test_helpers.dart';

/// Exercise the approval callback without starting any HTTP listener.
class _OfflineMcp extends McpController {
  @override
  McpServerState build() =>
      const McpServerState(running: true, token: 'fixture-mcp-token');

  @override
  Future<String?> regenerateToken() async {
    state = state.copyWith(token: 'new-fixture-token');
    return state.token;
  }
}

/// All input stays in memory. Neither a PTY nor an SSH socket is created.
class _Session extends TerminalSession {
  _Session(Host host, TestEnv env)
    : super(
        host: host,
        repository: HostRepository(dataDir: env.dataDir, secrets: env.secrets),
        knownHosts: KnownHostsStore(dataDir: env.dataDir),
        prompts: FakePrompts(),
      ) {
    status = SessionStatus.connected;
    terminal.onOutput = pasted.add;
  }

  final sent = <String>[];
  final pasted = <String>[];

  @override
  Future<void> connect({bool auto = false}) async {}

  @override
  void sendInput(String data) => sent.add(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnv env;
  late ProviderContainer ref;
  late ArcBridge bridge;
  late Json latest;
  const provider = {
    'id': 'openai',
    'name': '',
    'key': 'fixture-ai-key',
    'baseUrl': '',
    'protocol': 'openai',
    'models': 'manual, manual，other',
  };

  setUp(() async {
    env = TestEnv();
    ref = ProviderContainer(
      overrides: [
        ...env.overrides,
        mcpControllerProvider.overrideWith(_OfflineMcp.new),
        mcpApprovalProvider.overrideWithValue(
          (r) => bridge.assistantApprove(r),
        ),
        sessionFactoryProvider.overrideWithValue((host) => _Session(host, env)),
      ],
    );
    bridge = ArcBridge(ref);
    await ref.read(aiConfigProvider.future);
    await ref.read(aiHistoryProvider.future);
    await ref.read(snippetsProvider.future);
    bridge.attach((event) {
      if (event['type'] == 'state') latest = event['state'] as Json;
    });
  });

  tearDown(() async {
    bridge.dispose();
    ref.dispose();
    // Chat changes the selected model in the background. Wait for the
    // atomic rename before removing this test's temporary directory.
    await JsonFile(File('${env.dataDir.path}/ai.json')).flush();
    env.dispose();
  });

  Future<Json> prompt(String kind) async {
    await Future<void>.delayed(Duration.zero);
    await bridge.handle('sync', {});
    final prompt = latest['prompt'] as Json;
    expect(prompt['kind'], kind);
    return prompt;
  }

  Future<void> answer(Json prompt, bool value) async {
    await bridge.handle('answer', {'id': prompt['id'], 'value': value});
  }

  _Session openSession() =>
      ref.read(sessionsProvider.notifier).openLocal() as _Session;

  test(
    'provider models use the fake API and credentials stay out of snapshots',
    () async {
      env.ai.models['openai'] = ['listed'];
      expect(await bridge.handle('assistant.testProvider', provider), [
        'listed',
      ]);
      await bridge.handle('assistant.saveProvider', provider);
      expect(await bridge.handle('assistant.models', {'id': 'openai'}), [
        'manual',
        'other',
        'listed',
      ]);
      await bridge.handle('assistant.select', {
        'id': 'openai',
        'model': 'manual',
      });
      await bridge.handle('assistant.aiMode', {'mode': 'askAll'});
      await bridge.handle('sync', {});
      final state = latest['assistant'] as Json;
      expect(state['providerId'], 'openai');
      expect(state['selected'], 'manual');
      expect(state['mode'], 'askAll');
      expect(
        ref.read(aiConfigProvider.notifier).apiKey('openai'),
        'fixture-ai-key',
      );
      expect(jsonEncode(latest), isNot(contains('fixture-ai-key')));
      expect(jsonEncode(latest), isNot(contains('fixture-mcp-token')));
      await bridge.handle('assistant.removeProvider', {'id': 'openai'});
      expect(ref.read(aiConfigProvider.notifier).apiKey('openai'), isNull);
    },
  );

  test(
    'live AI tool approvals are preserved across pane focus changes',
    () async {
      final session = openSession();
      session.terminal.write('Visible text');
      await bridge.handle('assistant.saveProvider', provider);
      await bridge.handle('assistant.aiMode', {'mode': 'askAll'});
      env.ai.script.add(const [
        AiDone(
          AiTurn.assistant(
            '',
            toolCalls: [
              AiToolCall(
                id: 'reader',
                name: 'read_terminal',
                input: {'lines': 2},
              ),
            ],
          ),
        ),
      ]);
      final chat = aiChatProvider(session.id);
      await bridge.handle('assistant.chat', {
        'sessionId': session.id,
        'action': 'send',
        'providerId': 'openai',
        'model': 'manual',
        'text': 'Check recent output',
      });
      for (var i = 0; i < 200; i++) {
        if (ref.read(chat).messages.any((m) => m.tools.isNotEmpty)) break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final messages = bridge.assistantState()['messages'] as List;
      final tool = (messages.last['tools'] as List).single;
      expect(tool['state'], 'waiting');
      expect(tool['id'], 'reader');
      expect(env.ai.requests.single.turns.single.text, 'Check recent output');
      final other = openSession();
      expect(bridge.assistantState()['messages'], isEmpty);
      await bridge.handle('assistant.chat', {
        'action': 'attach',
        'sessionId': other.id,
        'on': true,
      });
      expect(bridge.assistantState()['attach'], isTrue);
      await bridge.handle('sessions.focus', {'id': session.id});
      expect(bridge.assistantState()['attach'], isFalse);
      expect(bridge.assistantState()['busy'], isTrue);
      // Clearing cancels a pending tool and must not send any terminal lines.
      await bridge.handle('assistant.chat', {
        'sessionId': session.id,
        'action': 'new',
      });
      await Future<void>.delayed(Duration.zero);
      expect(bridge.assistantState()['messages'], isEmpty);
      expect(env.ai.requests, hasLength(1));
    },
  );

  test(
    'MCP approvals display visible commands, queue and reject stale answers',
    () async {
      final request = ref.read(mcpApprovalProvider);
      final first = request(
        const McpCommandApproval(
          command: 'pwd\u200b',
          hostLabel: 'Atlas',
          readOnly: false,
        ),
      );
      final second = request(
        const McpHostMutationApproval(
          isUpdate: true,
          hostLabel: 'Beta',
          target: 'ops@example.test',
          authMethod: AuthMethod.password,
          changedFields: [McpHostField.username, McpHostField.password],
          updatesCredentials: true,
        ),
      );
      final firstPrompt = await prompt('assistant.mcp');
      expect(firstPrompt['data']['command'], 'pwd<U+200B>');
      expect(firstPrompt['data']['hidden'], isTrue);
      await answer(firstPrompt, false);
      expect(await first, isFalse);
      final next = await prompt('assistant.mcp');
      expect(next['data']['type'], 'update');
      expect(next['data']['fields'], ['username', 'password']);
      expect(next['data']['credentials'], isTrue);
      expect(next['data'], isNot(contains('password')));
      await answer(firstPrompt, false);
      await answer(next, true);
      expect(await second, isTrue);
    },
  );

  test(
    'MCP token reset or desktop detach invalidates a pending approval',
    () async {
      final request = ref.read(mcpApprovalProvider);
      final read = request(
        const McpReadTerminalApproval(hostLabel: 'Atlas', lines: 23),
      );
      final view = await prompt('assistant.mcp');
      expect(view['data']['lines'], 23);
      await bridge.handle('assistant.resetToken', {});
      await answer(view, true);
      expect(await read, isFalse);
      final open = request(const McpOpenSessionApproval(hostLabel: 'Atlas'));
      await prompt('assistant.mcp');
      bridge.detach();
      expect(await open, isFalse);
    },
  );

  test(
    'a failed snippet read blocks writes until the file is repaired',
    () async {
      await bridge.handle('assistant.editorOpen', {});
      final draft = bridge.assistantState()['editorId'];
      final file = File('${env.dataDir.path}/snippets.json');
      for (final source in [
        '',
        '{"snippets":[',
        '{"snippets":"bad"}',
        '{"snippets":[{"name":"valid","content":"pwd"},false]}',
        '{"snippets":[{"name":"missing code"}]}',
      ]) {
        await file.writeAsString(source);
        ref.invalidate(snippetsProvider);
        await expectLater(
          ref.read(snippetsProvider.future),
          throwsFormatException,
        );
        expect(bridge.assistantState()['snippetsError'], isTrue);
        await expectLater(
          bridge.handle('assistant.editorOpen', {}),
          throwsFormatException,
        );
        await expectLater(
          bridge.handle('assistant.saveSnippet', {
            'id': draft,
            'name': 'Example',
            'language': 'shell',
            'group': '',
            'description': '',
            'content': 'pwd',
          }),
          throwsFormatException,
        );
        expect(await file.readAsString(), source);
        expect(bridge.assistantState()['editorId'], draft);
      }
      await file.writeAsString(
        '{"snippets":[{"id":"old","name":"Old","content":"pwd"}]}',
      );
      await bridge.handle('assistant.retrySnippets', {});
      expect((await ref.read(snippetsProvider.future)).single.id, 'old');
      expect(bridge.assistantState()['snippetsError'], isFalse);
    },
  );

  test(
    'dirty snippet drafts can be kept, switched and explicitly discarded',
    () async {
      await bridge.handle('assistant.editorOpen', {});
      final id = bridge.assistantState()['editorId'];
      await bridge.handle('assistant.editorMeta', {
        'id': id,
        'name': 'sample',
        'language': 'python',
        'dirty': true,
      });
      await bridge.handle('assistant.editorOpen', {});
      await bridge.handle('assistant.editorActivate', {'id': id});
      expect(bridge.assistantState()['editorId'], id);
      final keep = bridge.handle('assistant.editorClose', {'id': id});
      final discard = await prompt('assistant.discard');
      expect(discard['data']['file'], 'sample.py');
      await answer(discard, false);
      expect(await keep, isFalse);
      expect(bridge.assistantState()['editors'], hasLength(2));
      final close = bridge.handle('assistant.editorClose', {'id': id});
      await answer(await prompt('assistant.discard'), true);
      expect(await close, isTrue);
      expect(bridge.assistantState()['editors'], hasLength(1));
      expect(bridge.assistantState()['editorId'], isNot(id));
    },
  );

  test(
    'insert and run resolve snippet parameters in the requested pane',
    () async {
      final first = openSession();
      final second = openSession();
      await bridge.handle('assistant.editorOpen', {});
      await bridge.handle('assistant.saveSnippet', {
        'id': bridge.assistantState()['editorId'],
        'name': 'Example',
        'language': 'shell',
        'group': 'Common',
        'description': '',
        'content': 'echo {{name}}',
      });
      final snippet = (bridge.assistantState()['snippets'] as List).single;
      expect(snippet['vars'], ['name']);
      expect(bridge.assistantState()['editorId'], isNull);
      final args = {
        'sessionId': first.id,
        'id': snippet['id'],
        'values': {'name': 'Atlas'},
      };
      await bridge.handle('assistant.runSnippet', {...args, 'execute': false});
      expect(first.pasted.join(), 'echo Atlas');
      expect(first.sent, isEmpty);
      await bridge.handle('assistant.runSnippet', {...args, 'execute': true});
      expect(first.sent, ['echo Atlas\r']);
      expect(second.pasted, isEmpty);
      expect(second.sent, isEmpty);
      expect(ref.read(sessionsProvider).activeId, first.id);
      await bridge.handle('assistant.deleteSnippet', {'id': snippet['id']});
      expect(bridge.assistantState()['snippets'], isEmpty);
    },
  );
}
