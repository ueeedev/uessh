import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'secret_store.dart';
import 'vault.dart';

/// A malformed local collection needs repair. Retrying the same bytes for
/// nearly forty seconds hides the error and keeps the editor in a spinner.
Duration? retryCollectionRead(int count, Object error) =>
    error is FormatException
    ? null
    : ProviderContainer.defaultRetry(count, error);

/// App support directory (hosts.json, known_hosts.json). Overridden in main().
final dataDirProvider = Provider<Directory>(
  (ref) => throw UnimplementedError('dataDirProvider not overridden'),
);

/// The app's encrypted secret store. Opened in main() and overridden.
final vaultProvider = Provider<Vault>(
  (ref) => throw UnimplementedError('vaultProvider not overridden'),
);

final secretStoreProvider = Provider<SecretStore>(
  (ref) => VaultSecretStore(ref.watch(vaultProvider)),
);
