part of 'bridge.dart';

/// The shared snapshot contains only card metadata. Secrets are fetched for a
/// single editor while the vault is unlocked and never enter the store.
extension WorkbenchBridge on ArcBridge {
  Json workbenchState() {
    final settings = ref.read(settingsProvider);
    final data = ref.read(hostsProvider);
    final keys = ref.read(keysProvider);
    final routes = ref.read(onionRoutesProvider);
    final forwards = ref.read(portForwardsProvider);
    final runtime = ref.read(forwardingRuntimeProvider);
    final checks = ref.read(reachabilityProvider);
    final geo = ref.read(hostGeoProvider);
    final hosts = data.value ?? const HostsData();
    final hostError = data.hasError
        ? '${currentL10n.loadHostsFailed} (hosts.json)'
        : null;
    final byId = {for (final h in hosts.hosts) h.id: h};

    Json forwardState(PortForwardRule rule) {
      final s = runtime[rule.id] ?? const ForwardRuntimeState();
      return {
        ...rule.toJson(),
        'displayName': rule.displayName,
        'address': rule.copyableAddress(actualPort: s.boundPort),
        'command': rule.sshCommandPreview(byId[rule.hostId]),
        'summary': rule.routeSummary,
        'boundPort': s.boundPort,
        'status': s.status.name,
        'error': s.error,
        'connections': s.activeConnections,
        'totalConnections': s.totalConnections,
        'up': formatTransferBytes(s.bytesUp),
        'down': formatTransferBytes(s.bytesDown),
      };
    }

    return {
      'loading': {
        'hosts': data.isLoading,
        'keys': keys.isLoading,
        'onion': routes.isLoading || data.isLoading,
        'forwarding': forwards.isLoading || data.isLoading,
      },
      'errors': {
        'hosts': hostError,
        'keys': keys.error?.toString(),
        'onion': routes.error?.toString() ?? hostError,
        'forwarding': forwards.error?.toString() ?? hostError,
      },
      'overview': settings.showHostOverview,
      'checks': settings.checksEnabled,
      'lastId': settings.lastConnectedHostId,
      'lastAt': settings.lastConnectedAt?.millisecondsSinceEpoch,
      'groups': [for (final g in hosts.groups) g.toJson()],
      'hosts': [
        for (final h in hosts.hosts)
          {
            ...h.toJson(),
            'displayName': h.displayName,
            'target': h.target,
            'reach': (checks[h.id]?.state ?? ReachState.unknown).name,
            'latency': checks[h.id]?.latency?.inMilliseconds,
          },
      ],
      // Flag images are fetched once per country, not sent on every update.
      'geo': {
        for (final item in geo.entries)
          item.key: {'code': item.value.countryCode, 'place': item.value.place},
      },
      'keys': [for (final k in keys.value ?? const <SshKey>[]) k.toJson()],
      'routes': [
        for (final r in routes.value ?? const <OnionRoute>[])
          {
            ...r.toJson(),
            'displayName': r.displayTitle(byId),
            'command': r.sshCommandPreview(byId),
            'available': r.resolve(byId) != null,
          },
      ],
      'forwards': [
        for (final rule in forwards.value ?? const <PortForwardRule>[])
          forwardState(rule),
      ],
    };
  }

  Future<dynamic> workbenchCall(String method, Json args) async {
    final l = currentL10n;
    String text(String field) => (args[field] as String? ?? '').trim();
    String? optional(String field) => text(field).isEmpty ? null : text(field);
    String requireField(String field, String message) =>
        optional(field) ?? (throw ArgumentError(message));
    int port(String field) {
      final n = int.tryParse('${args[field]}');
      if (n == null || n < 1 || n > 65535) {
        throw ArgumentError(l.forwardPortInvalid);
      }
      return n;
    }

    final id = optional('id');
    final hosts = ref.read(hostsProvider).value ?? const HostsData();
    final byId = {for (final h in hosts.hosts) h.id: h};
    final op = method.split('.').last;
    switch (op) {
      case 'refresh':
        ref.read(reachabilityProvider.notifier).refresh();
      case 'geo':
        ref.read(hostGeoProvider.notifier).request(text('address'));
      case 'flag':
        final item = ref
            .read(hostGeoProvider)
            .values
            .where((g) => g.countryCode == text('code') && g.flagSvg != null)
            .firstOrNull;
        if (item == null) return null;
        return 'data:image/svg+xml;base64,${base64Encode(utf8.encode(item.flagSvg!))}';
      case 'copy':
        await Clipboard.setData(ClipboardData(text: args['text'] as String));
      case 'importKey':
        final file = await openFile(confirmButtonText: l.importAction);
        if (file == null) return null;
        return {
          'name': file.name,
          'privateKey': (await file.readAsString()).trim(),
        };
      case 'connect':
        final host = byId[id];
        if (host == null) throw StateError(l.onionMissingHostBadge);
        return ref.read(sessionsProvider.notifier).open(host).id;
      case 'connectRoute':
        final route = (await ref.read(onionRoutesProvider.future))
            .where((r) => r.id == id)
            .firstOrNull;
        final chain = route?.resolve(byId);
        if (route == null || chain == null) {
          throw StateError(l.onionHostMissing);
        }
        return ref
            .read(sessionsProvider.notifier)
            .openOnion(
              jumpHosts: chain.jumps,
              targetHost: chain.target,
              label: route.displayTitle(byId),
            )
            .id;
      case 'hostSecrets':
        if (id == null || !byId.containsKey(id)) {
          throw StateError(l.onionMissingHostBadge);
        }
        final secrets = await ref.read(hostRepositoryProvider).readSecrets(id);
        return {
          'password': secrets.password ?? '',
          'privateKey': secrets.privateKey ?? '',
          'passphrase': secrets.passphrase ?? '',
        };
      case 'keySecrets':
        if (id == null ||
            !ref.read(keysProvider).requireValue.any((k) => k.id == id)) {
          throw StateError(l.keyDeletedError);
        }
        final secrets = await ref.read(keyRepositoryProvider).readSecrets(id);
        return {
          'privateKey': secrets.privateKey ?? '',
          'passphrase': secrets.passphrase ?? '',
        };
      case 'saveHost':
        if (id != null && !byId.containsKey(id)) {
          throw StateError(l.onionMissingHostBadge);
        }
        final method = AuthMethod.values.byName(text('authMethod'));
        final keyId = method == AuthMethod.key ? optional('keyId') : null;
        final groupId = optional('groupId');
        final newGroup = optional('newGroupName');
        if (groupId != null && hosts.groupById(groupId) == null) {
          throw ArgumentError(l.groupNameRequired);
        }
        final host = Host(
          id: id ?? Host.newId(),
          label: text('label'),
          address: requireField('address', l.addressRequired),
          username: requireField('username', l.usernameRequired),
          port: port('port'),
          authMethod: method,
          keyId: keyId,
          groupId: newGroup == null ? groupId : null,
          icon: HostIcon.fromJson(args['icon']),
        );
        final HostSecrets secrets;
        if (method == AuthMethod.password) {
          secrets = HostSecrets(password: args['password'] as String?);
        } else if (keyId != null) {
          if (!(await ref.read(keysProvider.future))
              .any((k) => k.id == keyId)) {
            throw StateError(l.keyDeletedError);
          }
          secrets = const HostSecrets();
        } else {
          final pem = text('privateKey');
          final pass = args['passphrase'] as String?;
          await inspectPrivateKey(pem, pass);
          secrets = HostSecrets(privateKey: pem, passphrase: pass);
        }
        await ref
            .read(hostsProvider.notifier)
            .save(host, secrets, newGroupName: newGroup);
      case 'saveGroup':
        final name = requireField('name', l.groupNameRequired);
        final api = ref.read(hostsProvider.notifier);
        if (id == null) {
          if (hosts.groupByName(name) != null) {
            throw ArgumentError(l.groupNameTaken);
          }
          await api.addGroup(name);
        } else {
          await api.renameGroup(id, name);
        }
      case 'saveKey':
        final name = requireField('name', l.nameRequired);
        final pem = text('privateKey');
        final pass = args['passphrase'] as String?;
        final info = await inspectPrivateKey(pem, pass, comment: name);
        final key = SshKey(
          id: id ?? SshKey.newId(),
          name: name,
          keyType: info.keyType,
          fingerprint: info.fingerprint,
          publicKey: info.publicKey,
        );
        await ref
            .read(keysProvider.notifier)
            .save(key, KeySecrets(privateKey: pem, passphrase: pass));
      case 'saveRoute':
        final jumps = (args['jumpHostIds'] as List).cast<String>();
        if (jumps.isEmpty) throw ArgumentError(l.onionNeedJumpError);
        final target = requireField('targetHostId', l.onionNeedTargetError);
        final all = {...jumps, target};
        if (all.length != jumps.length + 1) {
          throw ArgumentError(l.onionAlreadyInChain);
        }
        if (!all.every(byId.containsKey)) {
          throw ArgumentError(l.onionHostMissing);
        }
        final previous = (await ref.read(onionRoutesProvider.future))
            .where((r) => r.id == id)
            .firstOrNull;
        await ref
            .read(onionRoutesProvider.notifier)
            .save(
              OnionRoute(
                id: id ?? OnionRoute.newId(),
                name: text('name'),
                jumpHostIds: jumps,
                targetHostId: target,
                note: optional('note'),
                createdAt: previous?.createdAt,
              ),
            );
      case 'saveForward':
        final hostId = text('hostId');
        if (!byId.containsKey(hostId)) {
          throw ArgumentError(l.forwardHostMissing);
        }
        final type = ForwardType.values.byName(text('type'));
        final socks = type == ForwardType.dynamic;
        final previous = (await ref.read(portForwardsProvider.future))
            .where((r) => r.id == id)
            .firstOrNull;
        await ref
            .read(portForwardsProvider.notifier)
            .save(
              PortForwardRule(
                id: id ?? PortForwardRule.newId(),
                name: text('name'),
                type: type,
                hostId: hostId,
                bindHost: requireField('bindHost', l.forwardAddressRequired),
                bindPort: port('bindPort'),
                targetHost: socks
                    ? ''
                    : requireField('targetHost', l.forwardAddressRequired),
                targetPort: socks ? 0 : port('targetPort'),
                autoStart: args['autoStart'] == true,
                note: optional('note'),
                createdAt: previous?.createdAt,
              ),
            );
      case 'toggleForward':
        final rule = (await ref.read(portForwardsProvider.future))
            .firstWhere((r) => r.id == id);
        await ref.read(forwardingRuntimeProvider.notifier).toggle(rule);
      case 'stopAll':
        await ref.read(forwardingRuntimeProvider.notifier).stopAll();
      case 'deleteForward':
        await ref.read(portForwardsProvider.notifier).remove(id!);
      case 'deleteRoute':
        await ref.read(onionRoutesProvider.notifier).remove(id!);
      case 'deleteGroup':
        await ref.read(hostsProvider.notifier).deleteGroup(id!);
      case 'deleteHost':
        await ref.read(hostsProvider.notifier).remove(id!);
      case 'deleteKey':
        await ref.read(keysProvider.notifier).remove(id!);
      default:
        throw UnsupportedError(method);
    }
    changed();
    return null;
  }
}
