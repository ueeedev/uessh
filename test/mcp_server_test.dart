import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/material/app.dart';
import 'package:uessh/features/hosts/host.dart';
import 'package:uessh/features/hosts/host_repository.dart';
import 'package:uessh/features/hosts/hosts_providers.dart';
import 'package:uessh/features/keys/ssh_key.dart';
import 'package:uessh/material/features/mcp/mcp_approval_dialog.dart';
import 'package:uessh/features/mcp/mcp_controller.dart';
import 'package:uessh/features/mcp/mcp_server.dart';
import 'package:uessh/features/mcp/mcp_tools.dart';
import 'package:uessh/features/settings/app_settings.dart';
import 'package:uessh/features/terminal/known_hosts.dart';
import 'package:uessh/features/terminal/terminal_session.dart';

import 'test_helpers.dart';

class _FakeMcpSession extends TerminalSession {
  _FakeMcpSession(Host host, TestEnv env, {SessionStatus? initialStatus})
    : super(
        host: host,
        repository: HostRepository(dataDir: env.dataDir, secrets: env.secrets),
        knownHosts: KnownHostsStore(dataDir: env.dataDir),
        prompts: FakePrompts(),
      ) {
    status = initialStatus ?? SessionStatus.connected;
  }

  final ran = <String>[];
  String nextStdout = 'ok\n';
  String nextStderr = '';
  int nextExitCode = 0;

  @override
  Future<void> connect({bool auto = false}) async {
    status = SessionStatus.connected;
    notifyListeners();
  }

  @override
  Future<CommandResult> exec(
    String command, {
    Duration timeout = const Duration(seconds: 60),
    int maxBytes = 64 * 1024,
    void Function(String text)? onStdout,
    void Function(String text)? onStderr,
    Future<void>? cancel,
  }) async {
    ran.add(command);
    if (nextStdout.isNotEmpty) onStdout?.call(nextStdout);
    if (nextStderr.isNotEmpty) onStderr?.call(nextStderr);
    return CommandResult(
      stdout: nextStdout,
      stderr: nextStderr,
      exitCode: nextExitCode,
    );
  }
}

class _FakeBackend implements McpBackend {
  _FakeBackend(this.env);

  final TestEnv env;
  @override
  bool vaultUnlocked = true;
  @override
  McpApprovalMode approvalMode = McpApprovalMode.readOnlyAuto;

  final _sessions = <_FakeMcpSession>[];
  _FakeMcpSession? _active;
  final savedHosts = <Host>[];
  final savedGroups = <HostGroup>[
    const HostGroup(id: 'prod', name: 'Production'),
  ];
  final savedKeys = <SshKey>[];
  final hostSecrets = <String, HostSecrets>{};
  final approvalRequests = <McpApprovalRequest>[];
  bool approveNext = true;

  void addSession(_FakeMcpSession s, {bool active = true}) {
    _sessions.add(s);
    if (active) _active = s;
  }

  @override
  List<TerminalSession> get sessions => _sessions;

  @override
  TerminalSession? get activeSession => _active;

  @override
  TerminalSession? sessionById(String id) {
    for (final s in _sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<HostsData> loadHostsData() async => HostsData(
    groups: List.unmodifiable(savedGroups),
    hosts: List.unmodifiable(savedHosts),
  );

  @override
  Future<List<SshKey>> listKeys() async => List.unmodifiable(savedKeys);

  @override
  Future<HostSecrets> readHostSecrets(String hostId) async =>
      hostSecrets[hostId] ?? const HostSecrets();

  @override
  Future<Host> saveHost(
    Host host,
    HostSecrets secrets, {
    String? newGroupName,
  }) async {
    var nextHost = host;
    if (newGroupName != null) {
      final trimmed = newGroupName.trim();
      HostGroup? matched;
      for (final g in savedGroups) {
        if (g.name.toLowerCase() == trimmed.toLowerCase()) {
          matched = g;
          break;
        }
      }
      if (matched == null) {
        matched = HostGroup(id: generateId(), name: trimmed);
        savedGroups.add(matched);
      }
      nextHost = host.copyWith(groupId: matched.id);
    }
    final i = savedHosts.indexWhere((h) => h.id == nextHost.id);
    if (i >= 0) {
      savedHosts[i] = nextHost;
    } else {
      savedHosts.add(nextHost);
    }
    hostSecrets[nextHost.id] = secrets;
    return nextHost;
  }

  @override
  TerminalSession openHost(Host host) {
    final s = _FakeMcpSession(host, env);
    addSession(s);
    return s;
  }

  @override
  TerminalSession openLocal() {
    final s = _FakeMcpSession(localHost(), env);
    addSession(s);
    return s;
  }

  @override
  Future<bool> requestApproval(McpApprovalRequest request) async {
    approvalRequests.add(request);
    return approveNext;
  }

  void dispose() {
    for (final s in _sessions) {
      s.dispose();
    }
  }
}

Host _testHost({String id = 'srv-1', String label = 'prod-web'}) => Host(
  id: id,
  label: label,
  address: '10.0.0.10',
  port: 22,
  username: 'deploy',
  authMethod: AuthMethod.password,
  groupId: 'prod',
);

class _RealHttpOverrides extends HttpOverrides {}

HttpClient _realHttpClient() => HttpOverrides.runWithHttpOverrides(
  () => HttpClient(),
  _RealHttpOverrides(),
);

Future<(int, HttpHeaders, String)> _httpPost(
  int port,
  String path,
  Object body, {
  String? token,
  String? hostHeader,
  String? originHeader,
}) async {
  // Bypass TestWidgetsFlutterBinding's mock HttpOverrides for loopback tests.
  final client = _realHttpClient();
  try {
    final req = await client.postUrl(Uri.parse('http://127.0.0.1:$port$path'));
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (hostHeader != null) {
      req.headers.set(HttpHeaders.hostHeader, hostHeader);
    }
    if (originHeader != null) {
      req.headers.set('origin', originHeader);
    }
    req.headers.contentType = ContentType.json;
    req.write(body is String ? body : jsonEncode(body));
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    return (res.statusCode, res.headers, text);
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('MCP protocol & security', () {
    late TestEnv env;
    late _FakeBackend backend;
    late McpServer server;
    const token = 'test-secret-token-1234567890';

    setUp(() async {
      env = TestEnv();
      backend = _FakeBackend(env);
      backend.savedHosts.add(_testHost());
      final session = _FakeMcpSession(_testHost(), env);
      session.terminal.write('deploy@prod-web:~\$ ');
      backend.addSession(session);
      server = McpServer(executor: McpToolExecutor(backend), token: token);
      await server.start(0);
    });

    tearDown(() async {
      await server.stop();
      backend.dispose();
      env.dispose();
    });

    test(
      'rejects missing/wrong token, non-loopback host, and foreign origin',
      () async {
        final p = server.port!;

        final (s1, _, _) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
        });
        expect(s1, HttpStatus.unauthorized);

        final (s2, _, _) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
        }, token: 'wrong-token');
        expect(s2, HttpStatus.unauthorized);

        final (s3, _, _) = await _httpPost(
          p,
          '/mcp',
          {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
          token: token,
          hostHeader: 'evil.example.com',
        );
        expect(s3, HttpStatus.forbidden);

        final (s4, _, _) = await _httpPost(
          p,
          '/mcp',
          {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
          token: token,
          originHeader: 'https://evil.example.com',
        );
        expect(s4, HttpStatus.forbidden);
      },
    );

    test(
      'Streamable HTTP: initialize, notifications, tools/list, tools/call',
      () async {
        final p = server.port!;

        final (sInit, headers, bodyInit) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocolVersion': '2025-03-26'},
        }, token: token);
        expect(sInit, HttpStatus.ok);
        expect(headers.value('mcp-session-id'), isNotEmpty);
        final initJson = jsonDecode(bodyInit) as Map<String, dynamic>;
        expect(initJson['result']['protocolVersion'], '2025-03-26');
        expect(initJson['result']['serverInfo']['name'], 'uessh');

        // Notification returns 202 Accepted with no body.
        final (sNotif, _, bodyNotif) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }, token: token);
        expect(sNotif, HttpStatus.accepted);
        expect(bodyNotif, isEmpty);

        // tools/list returns all 7 tools.
        final (sList, _, bodyList) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/list',
        }, token: token);
        expect(sList, HttpStatus.ok);
        final tools = ((jsonDecode(bodyList) as Map)['result']['tools'] as List)
            .map((t) => (t as Map)['name'])
            .toSet();
        expect(
          tools,
          containsAll([
            'list_sessions',
            'list_hosts',
            'add_host',
            'update_host',
            'open_session',
            'run_command',
            'read_terminal',
          ]),
        );
      },
    );

    test('run_command executes read-only command and renders output in terminal', () async {
      final p = server.port!;
      final session = backend.activeSession! as _FakeMcpSession;
      session.nextStdout = 'Linux prod-web 6.8.0\n';

      final (status, _, body) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {
          'name': 'run_command',
          'arguments': {'command': 'uname -a'},
        },
      }, token: token);

      expect(status, HttpStatus.ok);
      expect(backend.approvalRequests, isEmpty, reason: 'read-only auto-runs');
      expect(session.ran, ['uname -a']);

      final result = (jsonDecode(body) as Map)['result'] as Map;
      expect(result['isError'], isNull);
      final text = ((result['content'] as List).first as Map)['text'] as String;
      expect(text, contains('exit code: 0'));
      expect(text, contains('Linux prod-web 6.8.0'));

      // The terminal itself displays the MCP box, command, output, and prompt.
      final screen = session.terminal.buffer.getText();
      expect(screen, contains('UESSH MCP'));
      expect(screen, contains('uname -a'));
      expect(screen, contains('Linux prod-web 6.8.0'));
      expect(screen, contains('exit 0'));
    });

    test('modifying commands require approval under readOnlyAuto and respect denial', () async {
      final p = server.port!;
      final session = backend.activeSession! as _FakeMcpSession;
      backend.approveNext = false;

      final (status, _, body) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'tools/call',
        'params': {
          'name': 'run_command',
          'arguments': {
            'command': 'touch /tmp/mcp-test',
            'purpose': 'create marker',
          },
        },
      }, token: token);

      expect(status, HttpStatus.ok);
      expect(backend.approvalRequests.length, 1);
      final req = backend.approvalRequests.single as McpCommandApproval;
      expect(req.command, 'touch /tmp/mcp-test');
      expect(req.purpose, 'create marker');
      expect(req.readOnly, isFalse);
      expect(session.ran, isEmpty);

      final result = (jsonDecode(body) as Map)['result'] as Map;
      expect(result['isError'], isTrue);

      // Approving lets it execute and show in terminal.
      backend.approveNext = true;
      final (_, _, body2) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 5,
        'method': 'tools/call',
        'params': {
          'name': 'run_command',
          'arguments': {'command': 'touch /tmp/mcp-test'},
        },
      }, token: token);
      expect(session.ran, ['touch /tmp/mcp-test']);
      expect(((jsonDecode(body2) as Map)['result'] as Map)['isError'], isNull);
    });

    test(
      'askAll prompts even for read-only commands and read_terminal',
      () async {
        backend.approvalMode = McpApprovalMode.askAll;
        backend.approveNext = false;
        final p = server.port!;

        final (_, _, cmdBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 6,
          'method': 'tools/call',
          'params': {
            'name': 'run_command',
            'arguments': {'command': 'ls -la'},
          },
        }, token: token);
        expect(
          ((jsonDecode(cmdBody) as Map)['result'] as Map)['isError'],
          isTrue,
        );
        expect(backend.approvalRequests.last, isA<McpCommandApproval>());

        final (_, _, readBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': {
            'name': 'read_terminal',
            'arguments': {'lines': 20},
          },
        }, token: token);
        expect(
          ((jsonDecode(readBody) as Map)['result'] as Map)['isError'],
          isTrue,
        );
        expect(backend.approvalRequests.last, isA<McpReadTerminalApproval>());
      },
    );

    test(
      'list_sessions, list_hosts, open_session, and read_terminal work',
      () async {
        final p = server.port!;

        final (_, _, sessionsBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 8,
          'method': 'tools/call',
          'params': {'name': 'list_sessions'},
        }, token: token);
        final sessionsText =
            ((((jsonDecode(sessionsBody) as Map)['result'] as Map)['content']
                            as List)
                        .first
                    as Map)['text']
                as String;
        expect(sessionsText, contains('prod-web'));
        expect(sessionsText, contains('"is_active": true'));

        final (_, _, hostsBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 9,
          'method': 'tools/call',
          'params': {'name': 'list_hosts'},
        }, token: token);
        final hostsText =
            ((((jsonDecode(hostsBody) as Map)['result'] as Map)['content']
                            as List)
                        .first
                    as Map)['text']
                as String;
        expect(hostsText, contains('srv-1'));
        expect(hostsText, contains('10.0.0.10'));
        expect(hostsText, contains('Production'));

        // open_session reuses existing connected session by default.
        final (_, _, openBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 10,
          'method': 'tools/call',
          'params': {
            'name': 'open_session',
            'arguments': {'host_id': 'srv-1'},
          },
        }, token: token);
        final openText =
            ((((jsonDecode(openBody) as Map)['result'] as Map)['content']
                            as List)
                        .first
                    as Map)['text']
                as String;
        expect(openText, contains('"reused": true'));

        // read_terminal returns terminal contents.
        final (_, _, readBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 11,
          'method': 'tools/call',
          'params': {
            'name': 'read_terminal',
            'arguments': {'lines': 20},
          },
        }, token: token);
        final readText =
            ((((jsonDecode(readBody) as Map)['result'] as Map)['content']
                            as List)
                        .first
                    as Map)['text']
                as String;
        expect(readText, contains('deploy@prod-web'));
      },
    );

    test('locked vault refuses all MCP tool calls', () async {
      backend.vaultUnlocked = false;
      final (_, _, body) = await _httpPost(server.port!, '/mcp', {
        'jsonrpc': '2.0',
        'id': 12,
        'method': 'tools/call',
        'params': {'name': 'list_sessions'},
      }, token: token);
      final result = (jsonDecode(body) as Map)['result'] as Map;
      expect(result['isError'], isTrue);
      expect(
        ((result['content'] as List).first as Map)['text'],
        contains('vault is locked'),
      );
    });

    test('add_host requires approval, creates host + group, and hides secrets', () async {
      final p = server.port!;
      backend.approveNext = false;

      // Declining approval makes no change.
      final (_, _, deniedBody) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 20,
        'method': 'tools/call',
        'params': {
          'name': 'add_host',
          'arguments': {
            'label': 'staging-db',
            'address': '10.0.1.20',
            'port': 2222,
            'username': 'admin',
            'password': 'super-secret-password',
            'group': 'Staging',
            'purpose': 'register staging database',
          },
        },
      }, token: token);
      final deniedResult = (jsonDecode(deniedBody) as Map)['result'] as Map;
      expect(deniedResult['isError'], isTrue);
      expect(backend.savedHosts, hasLength(1));
      final req = backend.approvalRequests.last as McpHostMutationApproval;
      expect(req.isUpdate, isFalse);
      expect(req.hostLabel, 'staging-db');
      expect(req.target, 'admin@10.0.1.20:2222');
      expect(req.groupName, 'Staging');
      expect(req.updatesCredentials, isTrue);
      expect(req.purpose, 'register staging database');

      // Approving saves host, creates group, stores password, never echoes it.
      backend.approveNext = true;
      final (okStatus, _, okBody) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 21,
        'method': 'tools/call',
        'params': {
          'name': 'add_host',
          'arguments': {
            'label': 'staging-db',
            'address': '10.0.1.20',
            'port': 2222,
            'username': 'admin',
            'password': 'super-secret-password',
            'group': 'Staging',
          },
        },
      }, token: token);
      expect(okStatus, HttpStatus.ok);
      final okResult = (jsonDecode(okBody) as Map)['result'] as Map;
      expect(okResult['isError'], isNull);
      final text =
          ((okResult['content'] as List).first as Map)['text'] as String;
      expect(text, isNot(contains('super-secret-password')));

      final payload = jsonDecode(text) as Map<String, dynamic>;
      expect(payload['created'], isTrue);
      final hostJson = payload['host'] as Map<String, dynamic>;
      expect(hostJson['label'], 'staging-db');
      expect(hostJson['address'], '10.0.1.20');
      expect(hostJson['port'], 2222);
      expect(hostJson['username'], 'admin');
      expect(hostJson['group'], 'Staging');

      final newId = hostJson['host_id'] as String;
      expect(backend.hostSecrets[newId]?.password, 'super-secret-password');
      expect(backend.savedHosts.any((h) => h.id == newId), isTrue);
    });

    test(
      'add_host supports saved key_id and validates invalid inputs',
      () async {
        final p = server.port!;
        backend.approvalMode = McpApprovalMode.allowAll;
        backend.savedKeys.add(
          const SshKey(
            id: 'k-work',
            name: 'Work Ed25519',
            keyType: 'ssh-ed25519',
          ),
        );

        // Infers auth_method="key" when key_id is provided.
        final (_, _, okBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 22,
          'method': 'tools/call',
          'params': {
            'name': 'add_host',
            'arguments': {
              'label': 'bastion',
              'address': '192.168.1.5',
              'username': 'ops',
              'key_id': 'k-work',
            },
          },
        }, token: token);
        final okResult = (jsonDecode(okBody) as Map)['result'] as Map;
        expect(okResult['isError'], isNull);
        expect(backend.approvalRequests, isEmpty, reason: 'allowAll auto-runs');
        final payload = jsonDecode(
          ((okResult['content'] as List).first as Map)['text'] as String,
        ) as Map<String, dynamic>;
        expect((payload['host'] as Map)['auth_method'], 'key');
        expect((payload['host'] as Map)['key_id'], 'k-work');

        // Rejects unknown key_id, bad port, invalid PEM, and missing key creds.
        for (final badArgs in [
          {
            'address': '10.0.0.1',
            'username': 'root',
            'key_id': 'nonexistent-key',
          },
          {'address': '10.0.0.1', 'username': 'root', 'port': 70000},
          {'address': 'bad host', 'username': 'root'},
          {'address': '10.0.0.1', 'username': 'root', 'auth_method': 'key'},
          {
            'address': '10.0.0.1',
            'username': 'root',
            'private_key': 'not-a-valid-pem',
          },
          {
            'address': '10.0.0.1',
            'username': 'root',
            'group': 'A',
            'group_id': 'prod',
          },
        ]) {
          final (_, _, errBody) = await _httpPost(p, '/mcp', {
            'jsonrpc': '2.0',
            'id': 23,
            'method': 'tools/call',
            'params': {'name': 'add_host', 'arguments': badArgs},
          }, token: token);
          expect(
            ((jsonDecode(errBody) as Map)['result'] as Map)['isError'],
            isTrue,
            reason: 'should reject $badArgs',
          );
        }
      },
    );

    test('update_host patches fields, preserves vault secrets, and supports ungrouping/clearing', () async {
      final p = server.port!;
      backend.hostSecrets['srv-1'] = const HostSecrets(
        password: 'existing-vault-password',
      );
      backend.savedKeys.add(const SshKey(id: 'k-prod', name: 'Prod Key'));

      // Partial update: change label & port; existing password & group remain intact.
      final (_, _, body1) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 30,
        'method': 'tools/call',
        'params': {
          'name': 'update_host',
          'arguments': {
            'host_id': 'srv-1',
            'label': 'prod-web-2',
            'port': 2200,
            'purpose': 'port migration',
          },
        },
      }, token: token);
      final res1 = (jsonDecode(body1) as Map)['result'] as Map;
      expect(res1['isError'], isNull);
      final req1 = backend.approvalRequests.last as McpHostMutationApproval;
      expect(req1.isUpdate, isTrue);
      expect(req1.changedFields, [McpHostField.label, McpHostField.port]);
      expect(req1.updatesCredentials, isFalse);
      expect(req1.clearsCredentials, isFalse);

      final updated1 = backend.savedHosts.firstWhere((h) => h.id == 'srv-1');
      expect(updated1.label, 'prod-web-2');
      expect(updated1.port, 2200);
      expect(updated1.groupId, 'prod');
      expect(backend.hostSecrets['srv-1']?.password, 'existing-vault-password');

      // Clear group ("") and clear password ("").
      final (_, _, body2) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 31,
        'method': 'tools/call',
        'params': {
          'name': 'update_host',
          'arguments': {'host_id': 'srv-1', 'group': '', 'password': ''},
        },
      }, token: token);
      expect(((jsonDecode(body2) as Map)['result'] as Map)['isError'], isNull);
      final req2 = backend.approvalRequests.last as McpHostMutationApproval;
      expect(req2.clearsCredentials, isTrue);
      expect(
        req2.changedFields,
        containsAll([McpHostField.group, McpHostField.password]),
      );
      final updated2 = backend.savedHosts.firstWhere((h) => h.id == 'srv-1');
      expect(updated2.groupId, isNull);
      expect(backend.hostSecrets['srv-1']?.password, isNull);

      // Switch auth_method to key using saved key_id.
      final (_, _, body3) = await _httpPost(p, '/mcp', {
        'jsonrpc': '2.0',
        'id': 32,
        'method': 'tools/call',
        'params': {
          'name': 'update_host',
          'arguments': {
            'host_id': 'srv-1',
            'auth_method': 'key',
            'key_id': 'k-prod',
          },
        },
      }, token: token);
      expect(((jsonDecode(body3) as Map)['result'] as Map)['isError'], isNull);
      final updated3 = backend.savedHosts.firstWhere((h) => h.id == 'srv-1');
      expect(updated3.authMethod, AuthMethod.key);
      expect(updated3.keyId, 'k-prod');

      // Rejects unknown host_id and empty update payload.
      for (final badArgs in [
        {'host_id': 'missing-host', 'label': 'x'},
        {'host_id': 'srv-1'},
      ]) {
        final (_, _, errBody) = await _httpPost(p, '/mcp', {
          'jsonrpc': '2.0',
          'id': 33,
          'method': 'tools/call',
          'params': {'name': 'update_host', 'arguments': badArgs},
        }, token: token);
        expect(
          ((jsonDecode(errBody) as Map)['result'] as Map)['isError'],
          isTrue,
        );
      }
    });

    test(
      'legacy HTTP+SSE transport streams endpoint and JSON-RPC responses',
      () async {
        final p = server.port!;
        final client = _realHttpClient();
        try {
          final req = await client.getUrl(Uri.parse('http://127.0.0.1:$p/sse'));
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
          final res = await req.close();
          expect(res.statusCode, HttpStatus.ok);

          final endpoint = Completer<String>();
          final reply = Completer<String>();
          var currentEvent = '';
          final sub = res
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .listen((line) {
                if (line.startsWith('event: ')) {
                  currentEvent = line.substring(7);
                } else if (line.startsWith('data: ')) {
                  final data = line.substring(6);
                  if (currentEvent == 'endpoint' && !endpoint.isCompleted) {
                    endpoint.complete(data);
                  } else if (currentEvent == 'message' && !reply.isCompleted) {
                    reply.complete(data);
                  }
                }
              });

          final msgPath = await endpoint.future.timeout(
            const Duration(seconds: 5),
          );
          expect(msgPath, startsWith('/messages?sessionId='));

          final (postStatus, _, _) = await _httpPost(p, msgPath, {
            'jsonrpc': '2.0',
            'id': 99,
            'method': 'ping',
          }, token: token);
          expect(postStatus, HttpStatus.accepted);

          final msg = await reply.future.timeout(const Duration(seconds: 5));
          final decoded = jsonDecode(msg) as Map<String, dynamic>;
          expect(decoded['id'], 99);
          expect(decoded['result'], isA<Map>());
          await sub.cancel();
        } finally {
          client.close(force: true);
        }
      },
    );
  });

  group('MCP UI & settings', () {
    late TestEnv env;
    setUp(() => env = TestEnv());
    tearDown(() => env.dispose());

    testWidgets(
      'enabling MCP in settings starts server and stores token in vault',
      (tester) async {
        // Pick a free port so tests never collide with a running uessh instance.
        final freePort = (await tester.runAsync(() async {
          final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
          final p = s.port;
          await s.close();
          return p;
        }))!;
        env.settings = AppSettings(
          language: AppLanguage.zh,
          mcpEnabled: false,
          mcpPort: freePort,
        );
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(overrides: env.overrides, child: const UesshApp()),
        );
        await settleIo(tester);

        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();
        await selectSettingsCategory(tester, SettingsCategory.mcp);

        final toggle = find.byKey(const ValueKey('mcp-enable'));
        await scrollTo(tester, toggle);
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

        await tester.tap(toggle);
        await settleIo(tester);
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(UesshApp)),
        );
        final mcp = container.read(mcpControllerProvider);
        expect(mcp.running, isTrue);
        expect(mcp.port, freePort);
        expect(mcp.token, isNotNull);

        // Token is stored in the encrypted vault, never in settings.json.
        final vaultToken = await tester.runAsync(
          () => env.secrets.read(mcpTokenSecretKey),
        );
        expect(vaultToken, mcp.token);
        final settingsFile = File('${env.dataDir.path}/settings.json');
        expect(settingsFile.readAsStringSync(), isNot(contains(mcp.token!)));

        // Cleanly turn off before teardown.
        await tester.tap(toggle);
        await settleIo(tester);
        await tester.pumpAndSettle();
        expect(container.read(mcpControllerProvider).running, isFalse);
      },
    );

    testWidgets(
      'approval dialog warns on hidden characters and returns user choice',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(overrides: env.overrides, child: const UesshApp()),
        );
        await settleIo(tester);

        final future = showMcpApprovalDialog(
          const McpCommandApproval(
            command: 'rm \u202E/tmp/x',
            hostLabel: 'prod-web (deploy@10.0.0.10:22)',
            readOnly: false,
            purpose: 'cleanup',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('mcp-approval-dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('<U+202E>'), findsOneWidget);
        expect(find.textContaining('cleanup'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('mcp-approve-deny')));
        await tester.pumpAndSettle();
        expect(await future, isFalse);
      },
    );

    testWidgets(
      'host mutation approval dialog shows target, changed fields, and credential notice',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(overrides: env.overrides, child: const UesshApp()),
        );
        await settleIo(tester);

        final future = showMcpApprovalDialog(
          const McpHostMutationApproval(
            isUpdate: true,
            hostLabel: 'prod-web',
            target: 'deploy@10.0.0.10:2222',
            authMethod: AuthMethod.password,
            groupName: 'Production',
            changedFields: [McpHostField.port, McpHostField.password],
            updatesCredentials: true,
            purpose: 'rotate port and password',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('MCP 请求修改主机'), findsOneWidget);
        expect(find.text('prod-web'), findsOneWidget);
        expect(find.text('deploy@10.0.0.10:2222'), findsOneWidget);
        expect(find.text('端口'), findsOneWidget);
        expect(find.text('密码'), findsOneWidget);
        expect(find.text('包含凭据更新（将加密存入保险库）'), findsOneWidget);
        expect(find.textContaining('rotate port and password'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('mcp-approve-allow')));
        await tester.pumpAndSettle();
        expect(await future, isTrue);
      },
    );

    test('live Riverpod MCP server persists add_host and update_host into hostsProvider & vault', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final freePort = probe.port;
      await probe.close();

      env.settings = AppSettings(
        language: AppLanguage.zh,
        mcpEnabled: true,
        mcpPort: freePort,
        mcpApprovalMode: McpApprovalMode.allowAll,
      );

      final container = ProviderContainer(overrides: env.overrides);
      addTearDown(container.dispose);

      final started = Completer<McpServerState>();
      final sub = container.listen(mcpControllerProvider, (_, next) {
        if (next.running && !started.isCompleted) started.complete(next);
      }, fireImmediately: true);
      addTearDown(sub.close);

      final mcpState = await started.future.timeout(const Duration(seconds: 5));
      final token = mcpState.token!;

      // Add a host via live MCP HTTP endpoint.
      final (addStatus, _, addBody) = await _httpPost(freePort, '/mcp', {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'add_host',
          'arguments': {
            'label': 'mcp-server-1',
            'address': '10.10.0.5',
            'port': 22,
            'username': 'ubuntu',
            'password': 'vault-only-secret',
            'group': 'MCP Group',
          },
        },
      }, token: token);
      expect(addStatus, HttpStatus.ok);

      final addPayload = jsonDecode(
        ((((jsonDecode(addBody) as Map)['result'] as Map)['content'] as List)
                    .first
                as Map)['text']
            as String,
      ) as Map<String, dynamic>;
      final hostId = (addPayload['host'] as Map)['host_id'] as String;

      // Visible in hostsProvider, password in vault, never in hosts.json.
      final hostsAfterAdd = await container.read(hostsProvider.future);
      expect(hostsAfterAdd.hosts.map((h) => h.label), ['mcp-server-1']);
      expect(hostsAfterAdd.groups.map((g) => g.name), ['MCP Group']);
      expect(
        await env.secrets.read('uessh.host.$hostId.password'),
        'vault-only-secret',
      );
      final hostsFileText = File('${env.dataDir.path}/hosts.json')
          .readAsStringSync();
      expect(hostsFileText, contains('mcp-server-1'));
      expect(hostsFileText, isNot(contains('vault-only-secret')));

      // Update the host via live MCP HTTP endpoint; password remains intact.
      final (updStatus, _, _) = await _httpPost(freePort, '/mcp', {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'update_host',
          'arguments': {'host_id': hostId, 'label': 'mcp-server-renamed'},
        },
      }, token: token);
      expect(updStatus, HttpStatus.ok);

      final hostsAfterUpd = container.read(hostsProvider).value!;
      expect(hostsAfterUpd.hosts.single.label, 'mcp-server-renamed');
      expect(
        await env.secrets.read('uessh.host.$hostId.password'),
        'vault-only-secret',
      );
    });
  });
}
