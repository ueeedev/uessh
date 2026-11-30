import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';

import '../../core/app_log.dart';
import '../ai/ai_chat.dart' show formatResult, terminalTail;
import '../ai/command_safety.dart' show isReadOnlyCommand;
import '../hosts/host.dart';
import '../keys/ssh_key.dart';
import '../settings/app_settings.dart' show McpApprovalMode;
import '../terminal/terminal_session.dart';

/// Result of calling one MCP tool.
class McpToolResult {
  const McpToolResult({required this.text, this.isError = false});

  final String text;
  final bool isError;

  Map<String, Object?> toJson() => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    if (isError) 'isError': true,
  };
}

/// Information passed to the user-facing approval prompt when an MCP client
/// asks to run a command, read terminal output, open a host, or mutate hosts.
sealed class McpApprovalRequest {
  const McpApprovalRequest();
}

class McpCommandApproval extends McpApprovalRequest {
  const McpCommandApproval({
    required this.command,
    required this.hostLabel,
    required this.readOnly,
    this.purpose = '',
  });

  final String command;
  final String hostLabel;
  final bool readOnly;
  final String purpose;
}

class McpReadTerminalApproval extends McpApprovalRequest {
  const McpReadTerminalApproval({required this.hostLabel, required this.lines});

  final String hostLabel;
  final int lines;
}

class McpOpenSessionApproval extends McpApprovalRequest {
  const McpOpenSessionApproval({required this.hostLabel});

  final String hostLabel;
}

/// Host fields that can be created or modified via MCP (used to display
/// localized change badges in the approval dialog without ever exposing secrets).
enum McpHostField {
  label,
  address,
  port,
  username,
  authMethod,
  group,
  keyId,
  password,
  privateKey,
  passphrase,
}

class McpHostMutationApproval extends McpApprovalRequest {
  const McpHostMutationApproval({
    required this.isUpdate,
    required this.hostLabel,
    required this.target,
    required this.authMethod,
    this.groupName,
    this.changedFields = const [],
    this.updatesCredentials = false,
    this.clearsCredentials = false,
    this.purpose = '',
  });

  final bool isUpdate;
  final String hostLabel;
  final String target;
  final AuthMethod authMethod;
  final String? groupName;
  final List<McpHostField> changedFields;
  final bool updatesCredentials;
  final bool clearsCredentials;
  final String purpose;
}

typedef McpApprovalCallback = Future<bool> Function(McpApprovalRequest request);

/// Bridge between the MCP protocol layer and uessh's sessions / hosts state.
abstract class McpBackend {
  bool get vaultUnlocked;
  McpApprovalMode get approvalMode;

  List<TerminalSession> get sessions;
  TerminalSession? get activeSession;
  TerminalSession? sessionById(String id);

  Future<HostsData> loadHostsData();
  Future<List<SshKey>> listKeys();
  Future<HostSecrets> readHostSecrets(String hostId);
  Future<Host> saveHost(Host host, HostSecrets secrets, {String? newGroupName});

  TerminalSession openHost(Host host);
  TerminalSession openLocal();

  Future<bool> requestApproval(McpApprovalRequest request);
}

/// JSON Schema definitions returned by `tools/list`.
final List<Map<String, Object?>> mcpToolDefinitions = [
  {
    'name': 'list_sessions',
    'description':
        'List all currently open terminal sessions in uessh (both SSH '
        'connections and local terminals), including their session_id, target '
        'host, connection status, and whether they are currently active.',
    'inputSchema': {
      'type': 'object',
      'properties': <String, Object?>{},
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'List terminal sessions',
      'readOnlyHint': true,
      'destructiveHint': false,
      'openWorldHint': false,
    },
  },
  {
    'name': 'list_hosts',
    'description':
        'List saved SSH hosts, host groups, and saved SSH key metadata in '
        'uessh (non-sensitive metadata only: host_id, label, address, port, '
        'username, auth_method, group_id, group, key_id). Never returns '
        'passwords or private keys.',
    'inputSchema': {
      'type': 'object',
      'properties': <String, Object?>{},
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'List saved hosts',
      'readOnlyHint': true,
      'destructiveHint': false,
      'openWorldHint': false,
    },
  },
  {
    'name': 'add_host',
    'description':
        'Create and save a new SSH host in uessh. Optional credentials '
        '(password, private_key, passphrase) are stored only in the encrypted '
        'vault and never echoed back. Requires user approval unless approval '
        'mode is allowAll.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'label': {
          'type': 'string',
          'description':
              'Friendly display name for the host card (optional; defaults to '
              'showing the address).',
        },
        'address': {
          'type': 'string',
          'description': 'Hostname or IP address of the SSH server.',
        },
        'port': {
          'type': 'integer',
          'description': 'SSH port (default 22, range 1–65535).',
        },
        'username': {'type': 'string', 'description': 'SSH login username.'},
        'auth_method': {
          'type': 'string',
          'enum': ['password', 'key'],
          'description':
              'Authentication method ("password" or "key"). Defaults to "key" '
              'if key_id or private_key is supplied, otherwise "password".',
        },
        'group_id': {
          'type': 'string',
          'description':
              'Existing host group_id from list_hosts (mutually exclusive with '
              'group).',
        },
        'group': {
          'type': 'string',
          'description':
              'Host group name; reuses an existing group (case-insensitive) or '
              'creates a new group (mutually exclusive with group_id).',
        },
        'key_id': {
          'type': 'string',
          'description':
              'Saved SSH key_id from list_hosts for auth_method "key" '
              '(mutually exclusive with private_key).',
        },
        'password': {
          'type': 'string',
          'description':
              'Optional SSH password for auth_method "password" (stored '
              'encrypted in vault; omit to ask on connect).',
        },
        'private_key': {
          'type': 'string',
          'description':
              'PEM-encoded private key for auth_method "key" when not using '
              'key_id (stored encrypted in vault).',
        },
        'passphrase': {
          'type': 'string',
          'description': 'Optional passphrase for private_key (stored encrypted in vault).',
        },
        'purpose': {
          'type': 'string',
          'description':
              'Short human-readable explanation shown in the approval dialog.',
        },
      },
      'required': ['address', 'username'],
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'Add SSH host',
      'readOnlyHint': false,
      'destructiveHint': false,
      'openWorldHint': false,
    },
  },
  {
    'name': 'update_host',
    'description':
        'Modify an existing saved SSH host in uessh by host_id. Only fields '
        'provided are updated; omitted fields and existing vault secrets are '
        'preserved. Pass "" for group/group_id to ungroup, or "" for '
        'password/private_key/passphrase/key_id to clear them. Requires user '
        'approval unless approval mode is allowAll.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'host_id': {
          'type': 'string',
          'description': 'Existing host_id from list_hosts.',
        },
        'label': {
          'type': 'string',
          'description':
              'New display name (pass "" to clear and display address).',
        },
        'address': {
          'type': 'string',
          'description': 'New hostname or IP address.',
        },
        'port': {
          'type': 'integer',
          'description': 'New SSH port (range 1–65535).',
        },
        'username': {
          'type': 'string',
          'description': 'New SSH login username.',
        },
        'auth_method': {
          'type': 'string',
          'enum': ['password', 'key'],
          'description': 'New authentication method ("password" or "key").',
        },
        'group_id': {
          'type': ['string', 'null'],
          'description':
              'Existing host group_id from list_hosts, or "" / null to ungroup '
              '(mutually exclusive with group).',
        },
        'group': {
          'type': ['string', 'null'],
          'description':
              'Host group name (reuses existing or creates new), or "" / null '
              'to ungroup (mutually exclusive with group_id).',
        },
        'key_id': {
          'type': ['string', 'null'],
          'description':
              'Saved SSH key_id from list_hosts for auth_method "key", or "" / '
              'null to detach (mutually exclusive with private_key).',
        },
        'password': {
          'type': ['string', 'null'],
          'description':
              'New SSH password for auth_method "password", or "" / null to '
              'clear saved password. Omit to keep existing password.',
        },
        'private_key': {
          'type': ['string', 'null'],
          'description':
              'New PEM-encoded private key for auth_method "key", or "" / null '
              'to clear. Omit to keep existing key.',
        },
        'passphrase': {
          'type': ['string', 'null'],
          'description':
              'New passphrase for private_key, or "" / null to clear. Omit to '
              'keep existing passphrase.',
        },
        'purpose': {
          'type': 'string',
          'description':
              'Short human-readable explanation shown in the approval dialog.',
        },
      },
      'required': ['host_id'],
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'Update SSH host',
      'readOnlyHint': false,
      'destructiveHint': false,
      'openWorldHint': false,
    },
  },
  {
    'name': 'open_session',
    'description':
        'Open a new terminal tab for a saved SSH host (by host_id or label) '
        'or for a local shell (host_id: "local"), wait for it to connect, and '
        'return its session_id.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'host_id': {
          'type': 'string',
          'description':
              'Saved host ID from list_hosts, or "local" for a local terminal.',
        },
        'label': {
          'type': 'string',
          'description':
              'Saved host label or address (used if host_id is omitted).',
        },
        'reuse_existing': {
          'type': 'boolean',
          'description':
              'If true (default), return an already-connected session for that '
              'host instead of opening a duplicate tab.',
        },
        'timeout_seconds': {
          'type': 'integer',
          'description': 'Seconds to wait for connection (default 15, max 60).',
        },
      },
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'Open terminal session',
      'readOnlyHint': false,
      'destructiveHint': false,
      'openWorldHint': true,
    },
  },
  {
    'name': 'run_command',
    'description':
        'Execute a shell command on a connected uessh terminal session and '
        'return its exit code, stdout, and stderr. The command and its live '
        'output are displayed inside the uessh terminal window. Modifying or '
        'sensitive commands require user approval in uessh.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'command': {
          'type': 'string',
          'description': 'Shell command to execute.',
        },
        'session_id': {
          'type': 'string',
          'description':
              'Target session_id from list_sessions. Defaults to the currently '
              'active terminal session.',
        },
        'purpose': {
          'type': 'string',
          'description':
              'Short human-readable explanation of why this command is run '
              '(shown in the approval dialog when confirmation is needed).',
        },
        'timeout_seconds': {
          'type': 'integer',
          'description':
              'Command timeout in seconds (default 60, range 5–300).',
        },
      },
      'required': ['command'],
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'Run shell command',
      'readOnlyHint': false,
      'destructiveHint': true,
      'openWorldHint': true,
    },
  },
  {
    'name': 'read_terminal',
    'description':
        'Read the most recent lines currently shown in a uessh terminal '
        'session (including recent scrollback).',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'session_id': {
          'type': 'string',
          'description':
              'Target session_id from list_sessions. Defaults to the currently '
              'active terminal session.',
        },
        'lines': {
          'type': 'integer',
          'description': 'Number of lines to read (default 80, range 1–500).',
        },
      },
      'additionalProperties': false,
    },
    'annotations': {
      'title': 'Read terminal output',
      'readOnlyHint': true,
      'destructiveHint': false,
      'openWorldHint': false,
    },
  },
];

/// Executes MCP tool calls against [backend] while enforcing vault lock state,
/// command safety classification, user approvals, and terminal visibility.
class McpToolExecutor {
  McpToolExecutor(this.backend);

  final McpBackend backend;

  static final _whitespace = RegExp(r'\s');

  Future<McpToolResult> call(
    String name,
    Map<String, Object?> arguments,
  ) async {
    if (!backend.vaultUnlocked) {
      return const McpToolResult(
        text: 'uessh vault is locked. Unlock uessh first.',
        isError: true,
      );
    }

    switch (name) {
      case 'list_sessions':
        return _listSessions();
      case 'list_hosts':
        return _listHosts();
      case 'add_host':
        return _addHost(arguments);
      case 'update_host':
        return _updateHost(arguments);
      case 'open_session':
        return _openSession(arguments);
      case 'run_command':
        return _runCommand(arguments);
      case 'read_terminal':
        return _readTerminal(arguments);
      default:
        return McpToolResult(text: 'Unknown tool "$name".', isError: true);
    }
  }

  McpToolResult _listSessions() {
    final activeId = backend.activeSession?.id;
    final items = [
      for (final s in backend.sessions)
        {
          'session_id': s.id,
          'label': s.host.displayName,
          'host_id': s.host.id,
          'target': s.isLocal ? 'local' : s.host.target,
          'status': s.status.name,
          'is_local': s.isLocal,
          'is_active': s.id == activeId,
          if (s.title != null && s.title!.isNotEmpty) 'title': s.title,
        },
    ];
    return McpToolResult(
      text: const JsonEncoder.withIndent('  ').convert({'sessions': items}),
    );
  }

  Map<String, Object?> _hostToJson(Host h, Map<String, String> groupNames) => {
    'host_id': h.id,
    'label': h.displayName,
    'address': h.address,
    'port': h.port,
    'username': h.username,
    'auth_method': h.authMethod.name,
    if (h.groupId != null && h.groupId!.isNotEmpty) 'group_id': h.groupId,
    if (h.groupId != null && groupNames.containsKey(h.groupId))
      'group': groupNames[h.groupId],
    if (h.keyId != null && h.keyId!.isNotEmpty) 'key_id': h.keyId,
  };

  Future<McpToolResult> _listHosts() async {
    final data = await backend.loadHostsData();
    final keys = await backend.listKeys();
    final groupNames = {for (final g in data.groups) g.id: g.name};
    return McpToolResult(
      text: const JsonEncoder.withIndent('  ').convert({
        'hosts': [for (final h in data.hosts) _hostToJson(h, groupNames)],
        'groups': [
          for (final g in data.groups) {'group_id': g.id, 'name': g.name},
        ],
        'keys': [
          for (final k in keys)
            {
              'key_id': k.id,
              'name': k.name,
              if (k.keyType != null) 'key_type': k.keyType,
              if (k.fingerprint != null) 'fingerprint': k.fingerprint,
            },
        ],
      }),
    );
  }

  static String? _validatePem(String pem, String? passphrase) {
    final trimmed = pem.trim();
    if (trimmed.isEmpty) return 'Private key must not be empty.';
    try {
      final encrypted = SSHKeyPair.isEncryptedPem(trimmed);
      if (encrypted && (passphrase == null || passphrase.isEmpty)) {
        // Encrypted key without stored passphrase is valid; uessh asks on connect.
        return null;
      }
      SSHKeyPair.fromPem(trimmed, encrypted ? passphrase : null);
      return null;
    } on SSHKeyDecryptError {
      return 'Invalid passphrase for private_key.';
    } catch (_) {
      return 'Unrecognized private_key format (expected OpenSSH or PEM RSA/ECDSA/Ed25519).';
    }
  }

  static (int?, String?) _parsePort(Object? raw, {required int defaultValue}) {
    if (raw == null) return (defaultValue, null);
    if (raw is int) {
      if (raw < 1 || raw > 65535) {
        return (null, 'Port must be an integer between 1 and 65535.');
      }
      return (raw, null);
    }
    if (raw is num && raw == raw.toInt()) {
      final v = raw.toInt();
      if (v < 1 || v > 65535) {
        return (null, 'Port must be an integer between 1 and 65535.');
      }
      return (v, null);
    }
    return (null, 'Port must be an integer between 1 and 65535.');
  }

  static (AuthMethod?, String?) _parseAuthMethod(Object? raw) {
    if (raw is! String) {
      return (null, '"auth_method" must be "password" or "key".');
    }
    return switch (raw.trim()) {
      'password' => (AuthMethod.password, null),
      'key' => (AuthMethod.key, null),
      _ => (null, '"auth_method" must be "password" or "key".'),
    };
  }

  Future<McpToolResult> _addHost(Map<String, Object?> args) async {
    final rawAddress = args['address'];
    if (rawAddress is! String || rawAddress.trim().isEmpty) {
      return const McpToolResult(text: 'Missing "address".', isError: true);
    }
    final address = rawAddress.trim();
    if (_whitespace.hasMatch(address)) {
      return const McpToolResult(
        text: '"address" must not contain whitespace.',
        isError: true,
      );
    }

    final rawUsername = args['username'];
    if (rawUsername is! String || rawUsername.trim().isEmpty) {
      return const McpToolResult(text: 'Missing "username".', isError: true);
    }
    final username = rawUsername.trim();
    if (_whitespace.hasMatch(username)) {
      return const McpToolResult(
        text: '"username" must not contain whitespace.',
        isError: true,
      );
    }

    final rawLabel = args['label'];
    if (rawLabel != null && rawLabel is! String) {
      return const McpToolResult(
        text: '"label" must be a string.',
        isError: true,
      );
    }
    final label = (rawLabel as String? ?? '').trim();

    final (port, portErr) = _parsePort(args['port'], defaultValue: 22);
    if (portErr != null) {
      return McpToolResult(text: portErr, isError: true);
    }

    final hasGroupId =
        args.containsKey('group_id') &&
        args['group_id'] != null &&
        args['group_id'].toString().trim().isNotEmpty;
    final hasGroupName =
        args.containsKey('group') &&
        args['group'] != null &&
        args['group'].toString().trim().isNotEmpty;
    if (hasGroupId && hasGroupName) {
      return const McpToolResult(
        text: 'Provide either "group_id" or "group", not both.',
        isError: true,
      );
    }

    final hostsData = await backend.loadHostsData();
    String? groupId;
    String? newGroupName;
    String? displayGroupName;
    if (hasGroupId) {
      final raw = args['group_id'];
      if (raw is! String) {
        return const McpToolResult(
          text: '"group_id" must be a string.',
          isError: true,
        );
      }
      final g = hostsData.groupById(raw.trim());
      if (g == null) {
        return McpToolResult(
          text: 'Group not found: ${raw.trim()}',
          isError: true,
        );
      }
      groupId = g.id;
      displayGroupName = g.name;
    } else if (hasGroupName) {
      final raw = args['group'];
      if (raw is! String) {
        return const McpToolResult(
          text: '"group" must be a string.',
          isError: true,
        );
      }
      newGroupName = raw.trim();
      displayGroupName =
          hostsData.groupByName(newGroupName)?.name ?? newGroupName;
    }

    final rawKeyId = args['key_id'];
    if (rawKeyId != null && rawKeyId is! String) {
      return const McpToolResult(
        text: '"key_id" must be a string.',
        isError: true,
      );
    }
    final keyId = (rawKeyId as String?)?.trim();
    final hasKeyId = keyId != null && keyId.isNotEmpty;

    final rawPrivateKey = args['private_key'];
    if (rawPrivateKey != null && rawPrivateKey is! String) {
      return const McpToolResult(
        text: '"private_key" must be a string.',
        isError: true,
      );
    }
    final privateKey = (rawPrivateKey as String?)?.trim();
    final hasPrivateKey = privateKey != null && privateKey.isNotEmpty;

    final rawPassphrase = args['passphrase'];
    if (rawPassphrase != null && rawPassphrase is! String) {
      return const McpToolResult(
        text: '"passphrase" must be a string.',
        isError: true,
      );
    }
    final passphrase = rawPassphrase as String?;
    final hasPassphrase = passphrase != null && passphrase.isNotEmpty;

    final rawPassword = args['password'];
    if (rawPassword != null && rawPassword is! String) {
      return const McpToolResult(
        text: '"password" must be a string.',
        isError: true,
      );
    }
    final password = rawPassword as String?;
    final hasPassword = password != null && password.isNotEmpty;

    late final AuthMethod authMethod;
    if (args.containsKey('auth_method') && args['auth_method'] != null) {
      final (parsed, err) = _parseAuthMethod(args['auth_method']);
      if (err != null) return McpToolResult(text: err, isError: true);
      authMethod = parsed!;
    } else {
      authMethod = (hasKeyId || hasPrivateKey)
          ? AuthMethod.key
          : AuthMethod.password;
    }

    HostSecrets secrets;
    String? finalKeyId;
    if (authMethod == AuthMethod.password) {
      if (hasKeyId || hasPrivateKey || hasPassphrase) {
        return const McpToolResult(
          text:
              '"key_id", "private_key", and "passphrase" require '
              '"auth_method": "key".',
          isError: true,
        );
      }
      secrets = HostSecrets(password: hasPassword ? password : null);
    } else {
      if (hasPassword) {
        return const McpToolResult(
          text: '"password" cannot be used with "auth_method": "key".',
          isError: true,
        );
      }
      if (hasKeyId && hasPrivateKey) {
        return const McpToolResult(
          text: 'Provide either "key_id" or "private_key", not both.',
          isError: true,
        );
      }
      if (!hasKeyId && !hasPrivateKey) {
        return const McpToolResult(
          text: 'Key authentication requires "key_id" or "private_key".',
          isError: true,
        );
      }
      if (hasKeyId) {
        if (hasPassphrase) {
          return const McpToolResult(
            text: '"passphrase" only applies to an inline "private_key".',
            isError: true,
          );
        }
        final keys = await backend.listKeys();
        if (!keys.any((k) => k.id == keyId)) {
          return McpToolResult(
            text: 'Saved key not found: $keyId',
            isError: true,
          );
        }
        finalKeyId = keyId;
        secrets = const HostSecrets();
      } else {
        final pemErr = _validatePem(privateKey!, passphrase);
        if (pemErr != null) {
          return McpToolResult(text: pemErr, isError: true);
        }
        secrets = HostSecrets(
          privateKey: privateKey,
          passphrase: hasPassphrase ? passphrase : null,
        );
      }
    }

    final host = Host(
      id: Host.newId(),
      label: label,
      address: address,
      port: port!,
      username: username,
      authMethod: authMethod,
      groupId: newGroupName == null ? groupId : null,
      keyId: finalKeyId,
    );

    final purpose = args['purpose'] is String ? args['purpose'] as String : '';
    final updatesCreds = hasPassword || hasPrivateKey || hasPassphrase;

    if (backend.approvalMode != McpApprovalMode.allowAll) {
      final ok = await backend.requestApproval(
        McpHostMutationApproval(
          isUpdate: false,
          hostLabel: host.displayName,
          target: host.target,
          authMethod: host.authMethod,
          groupName: displayGroupName,
          updatesCredentials: updatesCreds,
          purpose: purpose,
        ),
      );
      if (!ok) {
        return const McpToolResult(
          text: 'The user declined to add this host.',
          isError: true,
        );
      }
    }

    final saved = await backend.saveHost(
      host,
      secrets,
      newGroupName: newGroupName,
    );
    final refreshed = await backend.loadHostsData();
    final groupNames = {for (final g in refreshed.groups) g.id: g.name};
    log.info(
      'mcp',
      'Added host ${saved.id}: ${saved.displayName} (${saved.target})',
    );
    return McpToolResult(
      text: const JsonEncoder.withIndent('  ')
          .convert({'created': true, 'host': _hostToJson(saved, groupNames)}),
    );
  }

  Future<McpToolResult> _updateHost(Map<String, Object?> args) async {
    final rawId = args['host_id'];
    if (rawId is! String || rawId.trim().isEmpty) {
      return const McpToolResult(text: 'Missing "host_id".', isError: true);
    }
    final hostId = rawId.trim();

    const mutableKeys = {
      'label',
      'address',
      'port',
      'username',
      'auth_method',
      'group_id',
      'group',
      'key_id',
      'password',
      'private_key',
      'passphrase',
    };
    if (!args.keys.any(mutableKeys.contains)) {
      return const McpToolResult(
        text: 'Provide at least one field to update.',
        isError: true,
      );
    }

    final hostsData = await backend.loadHostsData();
    Host? existing;
    for (final h in hostsData.hosts) {
      if (h.id == hostId) {
        existing = h;
        break;
      }
    }
    if (existing == null) {
      return McpToolResult(text: 'Host not found: $hostId', isError: true);
    }

    final changed = <McpHostField>[];

    // Basic fields
    var nextLabel = existing.label;
    if (args.containsKey('label')) {
      final raw = args['label'];
      if (raw is! String) {
        return const McpToolResult(
          text: '"label" must be a string.',
          isError: true,
        );
      }
      nextLabel = raw.trim();
      if (nextLabel != existing.label) changed.add(McpHostField.label);
    }

    var nextAddress = existing.address;
    if (args.containsKey('address')) {
      final raw = args['address'];
      if (raw is! String || raw.trim().isEmpty) {
        return const McpToolResult(
          text: '"address" must be a non-empty string.',
          isError: true,
        );
      }
      nextAddress = raw.trim();
      if (_whitespace.hasMatch(nextAddress)) {
        return const McpToolResult(
          text: '"address" must not contain whitespace.',
          isError: true,
        );
      }
      if (nextAddress != existing.address) changed.add(McpHostField.address);
    }

    var nextPort = existing.port;
    if (args.containsKey('port')) {
      final (parsed, err) = _parsePort(
        args['port'],
        defaultValue: existing.port,
      );
      if (err != null) return McpToolResult(text: err, isError: true);
      nextPort = parsed!;
      if (nextPort != existing.port) changed.add(McpHostField.port);
    }

    var nextUsername = existing.username;
    if (args.containsKey('username')) {
      final raw = args['username'];
      if (raw is! String || raw.trim().isEmpty) {
        return const McpToolResult(
          text: '"username" must be a non-empty string.',
          isError: true,
        );
      }
      nextUsername = raw.trim();
      if (_whitespace.hasMatch(nextUsername)) {
        return const McpToolResult(
          text: '"username" must not contain whitespace.',
          isError: true,
        );
      }
      if (nextUsername != existing.username) changed.add(McpHostField.username);
    }

    // Group update
    if (args.containsKey('group_id') && args.containsKey('group')) {
      return const McpToolResult(
        text: 'Provide either "group_id" or "group", not both.',
        isError: true,
      );
    }
    var nextGroupId = existing.groupId;
    String? newGroupName;
    String? displayGroupName = hostsData.groupById(existing.groupId)?.name;
    if (args.containsKey('group_id')) {
      final raw = args['group_id'];
      if (raw != null && raw is! String) {
        return const McpToolResult(
          text: '"group_id" must be a string or null.',
          isError: true,
        );
      }
      final idStr = (raw as String?)?.trim() ?? '';
      if (idStr.isEmpty) {
        nextGroupId = null;
        displayGroupName = null;
      } else {
        final g = hostsData.groupById(idStr);
        if (g == null) {
          return McpToolResult(text: 'Group not found: $idStr', isError: true);
        }
        nextGroupId = g.id;
        displayGroupName = g.name;
      }
      if (nextGroupId != existing.groupId) changed.add(McpHostField.group);
    } else if (args.containsKey('group')) {
      final raw = args['group'];
      if (raw != null && raw is! String) {
        return const McpToolResult(
          text: '"group" must be a string or null.',
          isError: true,
        );
      }
      final nameStr = (raw as String?)?.trim() ?? '';
      if (nameStr.isEmpty) {
        nextGroupId = null;
        displayGroupName = null;
        if (existing.groupId != null) changed.add(McpHostField.group);
      } else {
        final matched = hostsData.groupByName(nameStr);
        newGroupName = nameStr;
        displayGroupName = matched?.name ?? nameStr;
        if (matched == null || matched.id != existing.groupId) {
          changed.add(McpHostField.group);
        }
      }
    }

    // Auth method & credentials
    var nextAuth = existing.authMethod;
    if (args.containsKey('auth_method')) {
      final (parsed, err) = _parseAuthMethod(args['auth_method']);
      if (err != null) return McpToolResult(text: err, isError: true);
      nextAuth = parsed!;
      if (nextAuth != existing.authMethod) {
        changed.add(McpHostField.authMethod);
      }
    }

    final existingSecrets = await backend.readHostSecrets(existing.id);
    final hasPasswordArg = args.containsKey('password');
    final hasKeyIdArg = args.containsKey('key_id');
    final hasPrivateKeyArg = args.containsKey('private_key');
    final hasPassphraseArg = args.containsKey('passphrase');

    if (hasPasswordArg &&
        args['password'] != null &&
        args['password'] is! String) {
      return const McpToolResult(
        text: '"password" must be a string or null.',
        isError: true,
      );
    }
    if (hasKeyIdArg && args['key_id'] != null && args['key_id'] is! String) {
      return const McpToolResult(
        text: '"key_id" must be a string or null.',
        isError: true,
      );
    }
    if (hasPrivateKeyArg &&
        args['private_key'] != null &&
        args['private_key'] is! String) {
      return const McpToolResult(
        text: '"private_key" must be a string or null.',
        isError: true,
      );
    }
    if (hasPassphraseArg &&
        args['passphrase'] != null &&
        args['passphrase'] is! String) {
      return const McpToolResult(
        text: '"passphrase" must be a string or null.',
        isError: true,
      );
    }

    final passwordArg = args['password'] as String?;
    final keyIdArg = (args['key_id'] as String?)?.trim();
    final privateKeyArg = (args['private_key'] as String?)?.trim();
    final passphraseArg = args['passphrase'] as String?;

    String? nextKeyId;
    late final HostSecrets nextSecrets;
    var updatesCreds = false;
    var clearsCreds = false;

    if (nextAuth == AuthMethod.password) {
      if ((keyIdArg != null && keyIdArg.isNotEmpty) ||
          (privateKeyArg != null && privateKeyArg.isNotEmpty) ||
          (passphraseArg != null && passphraseArg.isNotEmpty)) {
        return const McpToolResult(
          text:
              'Host uses "password" authentication; set "auth_method": "key" '
              'to configure key credentials.',
          isError: true,
        );
      }
      nextKeyId = null;
      String? nextPassword;
      if (hasPasswordArg) {
        if (passwordArg == null || passwordArg.isEmpty) {
          nextPassword = null;
          if (existingSecrets.password != null &&
              existingSecrets.password!.isNotEmpty) {
            clearsCreds = true;
            changed.add(McpHostField.password);
          }
        } else {
          nextPassword = passwordArg;
          updatesCreds = true;
          changed.add(McpHostField.password);
        }
      } else {
        nextPassword = existing.authMethod == AuthMethod.password
            ? existingSecrets.password
            : null;
      }
      nextSecrets = HostSecrets(password: nextPassword);
    } else {
      if (passwordArg != null && passwordArg.isNotEmpty) {
        return const McpToolResult(
          text:
              'Host uses "key" authentication; set "auth_method": "password" '
              'to configure a password.',
          isError: true,
        );
      }
      final setsKeyId = keyIdArg != null && keyIdArg.isNotEmpty;
      final setsPrivateKey = privateKeyArg != null && privateKeyArg.isNotEmpty;
      if (setsKeyId && setsPrivateKey) {
        return const McpToolResult(
          text: 'Provide either "key_id" or "private_key", not both.',
          isError: true,
        );
      }

      if (hasKeyIdArg) {
        if (!setsKeyId) {
          nextKeyId = null;
          if (existing.keyId != null) changed.add(McpHostField.keyId);
        } else {
          final keys = await backend.listKeys();
          if (!keys.any((k) => k.id == keyIdArg)) {
            return McpToolResult(
              text: 'Saved key not found: $keyIdArg',
              isError: true,
            );
          }
          nextKeyId = keyIdArg;
          if (nextKeyId != existing.keyId) changed.add(McpHostField.keyId);
        }
      } else if (setsPrivateKey) {
        nextKeyId = null;
        if (existing.keyId != null) changed.add(McpHostField.keyId);
      } else {
        nextKeyId = existing.authMethod == AuthMethod.key
            ? existing.keyId
            : null;
      }

      if (nextKeyId != null) {
        if (passphraseArg != null && passphraseArg.isNotEmpty) {
          return const McpToolResult(
            text: '"passphrase" only applies to an inline "private_key".',
            isError: true,
          );
        }
        nextSecrets = const HostSecrets();
      } else {
        String? nextPrivateKey;
        if (hasPrivateKeyArg) {
          if (!setsPrivateKey) {
            nextPrivateKey = null;
            if (existingSecrets.privateKey != null &&
                existingSecrets.privateKey!.isNotEmpty) {
              clearsCreds = true;
              changed.add(McpHostField.privateKey);
            }
          } else {
            nextPrivateKey = privateKeyArg;
            updatesCreds = true;
            changed.add(McpHostField.privateKey);
          }
        } else {
          nextPrivateKey = existing.authMethod == AuthMethod.key
              ? existingSecrets.privateKey
              : null;
        }

        String? nextPassphrase;
        if (hasPassphraseArg) {
          if (passphraseArg == null || passphraseArg.isEmpty) {
            nextPassphrase = null;
            if (existingSecrets.passphrase != null &&
                existingSecrets.passphrase!.isNotEmpty) {
              clearsCreds = true;
              changed.add(McpHostField.passphrase);
            }
          } else {
            nextPassphrase = passphraseArg;
            updatesCreds = true;
            changed.add(McpHostField.passphrase);
          }
        } else {
          nextPassphrase = existing.authMethod == AuthMethod.key
              ? existingSecrets.passphrase
              : null;
        }

        if (nextPrivateKey == null || nextPrivateKey.isEmpty) {
          return const McpToolResult(
            text: 'Key authentication requires "key_id" or "private_key".',
            isError: true,
          );
        }
        if (hasPrivateKeyArg || hasPassphraseArg) {
          final pemErr = _validatePem(nextPrivateKey, nextPassphrase);
          if (pemErr != null) {
            return McpToolResult(text: pemErr, isError: true);
          }
        }
        nextSecrets = HostSecrets(
          privateKey: nextPrivateKey,
          passphrase: nextPassphrase,
        );
      }
    }

    final nextHost = existing.copyWith(
      label: nextLabel,
      address: nextAddress,
      port: nextPort,
      username: nextUsername,
      authMethod: nextAuth,
      groupId: newGroupName == null ? nextGroupId : null,
      keyId: nextKeyId,
    );

    final purpose = args['purpose'] is String ? args['purpose'] as String : '';
    if (backend.approvalMode != McpApprovalMode.allowAll) {
      final ok = await backend.requestApproval(
        McpHostMutationApproval(
          isUpdate: true,
          hostLabel: nextHost.displayName,
          target: nextHost.target,
          authMethod: nextHost.authMethod,
          groupName: displayGroupName,
          changedFields: changed,
          updatesCredentials: updatesCreds,
          clearsCredentials: clearsCreds,
          purpose: purpose,
        ),
      );
      if (!ok) {
        return const McpToolResult(
          text: 'The user declined to update this host.',
          isError: true,
        );
      }
    }

    final saved = await backend.saveHost(
      nextHost,
      nextSecrets,
      newGroupName: newGroupName,
    );
    final refreshed = await backend.loadHostsData();
    final groupNames = {for (final g in refreshed.groups) g.id: g.name};
    log.info(
      'mcp',
      'Updated host ${saved.id}: ${saved.displayName} (${saved.target})',
    );
    return McpToolResult(
      text: const JsonEncoder.withIndent('  ')
          .convert({'updated': true, 'host': _hostToJson(saved, groupNames)}),
    );
  }

  Future<McpToolResult> _openSession(Map<String, Object?> args) async {
    final hostId = args['host_id'] is String
        ? (args['host_id'] as String).trim()
        : null;
    final label = args['label'] is String
        ? (args['label'] as String).trim()
        : null;
    final reuseExisting = args['reuse_existing'] is bool
        ? args['reuse_existing'] as bool
        : true;
    final timeoutSecs = ((args['timeout_seconds'] as num?)?.toInt() ?? 15)
        .clamp(3, 60);

    final isLocalRequest = hostId == 'local' || hostId == localHostId;
    Host? targetHost;
    if (!isLocalRequest) {
      if ((hostId == null || hostId.isEmpty) &&
          (label == null || label.isEmpty)) {
        return const McpToolResult(
          text: 'Provide "host_id" (or "local") or "label".',
          isError: true,
        );
      }
      final hosts = (await backend.loadHostsData()).hosts;
      for (final h in hosts) {
        if (hostId != null && hostId.isNotEmpty && h.id == hostId) {
          targetHost = h;
          break;
        }
        if (label != null &&
            label.isNotEmpty &&
            (h.displayName == label || h.address == label)) {
          targetHost = h;
          break;
        }
      }
      if (targetHost == null) {
        return McpToolResult(
          text: 'Host not found: ${hostId ?? label}',
          isError: true,
        );
      }
    }

    if (reuseExisting) {
      for (final existing in backend.sessions) {
        final match = isLocalRequest
            ? existing.isLocal
            : (!existing.isLocal && existing.host.id == targetHost!.id);
        if (match && existing.status == SessionStatus.connected) {
          return McpToolResult(
            text: const JsonEncoder.withIndent('  ').convert({
              'session_id': existing.id,
              'label': existing.host.displayName,
              'target': existing.isLocal ? 'local' : existing.host.target,
              'status': existing.status.name,
              'reused': true,
            }),
          );
        }
      }
    }

    final display = isLocalRequest
        ? 'Local terminal'
        : '${targetHost!.displayName} (${targetHost.target})';
    if (backend.approvalMode == McpApprovalMode.askAll) {
      final ok = await backend.requestApproval(
        McpOpenSessionApproval(hostLabel: display),
      );
      if (!ok) {
        return const McpToolResult(
          text: 'The user declined to open this session.',
          isError: true,
        );
      }
    }

    final session = isLocalRequest
        ? backend.openLocal()
        : backend.openHost(targetHost!);

    // Wait for the session to connect or fail.
    if (session.status == SessionStatus.connecting) {
      final settled = Completer<void>();
      void listener() {
        if (session.status != SessionStatus.connecting &&
            !settled.isCompleted) {
          settled.complete();
        }
      }

      session.addListener(listener);
      try {
        await settled.future.timeout(
          Duration(seconds: timeoutSecs),
          onTimeout: () {},
        );
      } finally {
        session.removeListener(listener);
      }
    }

    final failed = session.status == SessionStatus.failed;
    return McpToolResult(
      isError: failed,
      text: const JsonEncoder.withIndent('  ').convert({
        'session_id': session.id,
        'label': session.host.displayName,
        'target': session.isLocal ? 'local' : session.host.target,
        'status': session.status.name,
        if (session.error != null) 'error': session.error,
        'reused': false,
      }),
    );
  }

  TerminalSession? _resolveSession(Map<String, Object?> args) {
    final sessionId = args['session_id'];
    if (sessionId is String && sessionId.trim().isNotEmpty) {
      return backend.sessionById(sessionId.trim());
    }
    return backend.activeSession;
  }

  Future<McpToolResult> _runCommand(Map<String, Object?> args) async {
    final command = args['command'];
    if (command is! String || command.trim().isEmpty) {
      return const McpToolResult(text: 'Missing "command".', isError: true);
    }
    final session = _resolveSession(args);
    if (session == null) {
      return const McpToolResult(
        text:
            'No matching terminal session is open. Use list_sessions or '
            'open_session first.',
        isError: true,
      );
    }
    if (session.status != SessionStatus.connected) {
      return McpToolResult(
        text:
            'Session "${session.id}" is not connected (status: '
            '${session.status.name}).',
        isError: true,
      );
    }

    // Read-only classification knows POSIX shells; PowerShell on Windows
    // always asks under readOnlyAuto.
    final readOnly =
        !(session.isLocal && Platform.isWindows) && isReadOnlyCommand(command);
    final purpose = args['purpose'] is String ? args['purpose'] as String : '';
    final timeoutSecs = ((args['timeout_seconds'] as num?)?.toInt() ?? 60)
        .clamp(5, 300);

    final ask = switch (backend.approvalMode) {
      McpApprovalMode.allowAll => false,
      McpApprovalMode.askAll => true,
      McpApprovalMode.readOnlyAuto => !readOnly,
    };

    if (ask) {
      final hostLabel = session.isLocal
          ? session.host.displayName
          : '${session.host.displayName} (${session.host.target})';
      final ok = await backend.requestApproval(
        McpCommandApproval(
          command: command,
          hostLabel: hostLabel,
          readOnly: readOnly,
          purpose: purpose,
        ),
      );
      if (!ok) {
        return const McpToolResult(
          text: 'The user declined to run this command.',
          isError: true,
        );
      }
    }

    if (session.status != SessionStatus.connected) {
      return const McpToolResult(
        text: 'Not connected to the server; the command did not run.',
        isError: true,
      );
    }

    // Log only the program name and length: arguments may hold secrets.
    log.info(
      'mcp',
      'Running command: '
          '${command.trim().split(RegExp(r'\s+')).first} '
          '(${command.length} chars) on ${session.id}',
    );

    try {
      // Displayed live inside the terminal with the UESSH MCP header box.
      final result = await session.execShown(
        command,
        label: 'MCP',
        timeout: Duration(seconds: timeoutSecs),
      );
      return McpToolResult(text: formatResult(result));
    } catch (e) {
      return McpToolResult(
        text: 'Could not run the command: $e',
        isError: true,
      );
    }
  }

  Future<McpToolResult> _readTerminal(Map<String, Object?> args) async {
    final session = _resolveSession(args);
    if (session == null) {
      return const McpToolResult(
        text:
            'No matching terminal session is open. Use list_sessions or '
            'open_session first.',
        isError: true,
      );
    }
    final lines = ((args['lines'] as num?)?.toInt() ?? 80).clamp(1, 500);
    if (backend.approvalMode == McpApprovalMode.askAll) {
      final hostLabel = session.isLocal
          ? session.host.displayName
          : '${session.host.displayName} (${session.host.target})';
      final ok = await backend.requestApproval(
        McpReadTerminalApproval(hostLabel: hostLabel, lines: lines),
      );
      if (!ok) {
        return const McpToolResult(
          text: 'The user declined to share the terminal.',
          isError: true,
        );
      }
    }
    final tail = terminalTail(session, lines: lines);
    return McpToolResult(text: tail.isEmpty ? '(the terminal is empty)' : tail);
  }
}
