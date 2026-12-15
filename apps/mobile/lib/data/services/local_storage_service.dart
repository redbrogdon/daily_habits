import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/json_validation.dart';
import '../../utils/result.dart';

/// Default raw UTF-8 byte ceiling per stored JSON document (512 KiB).
///
/// Serves as an internal safeguard against unbounded preference entries while
/// comfortably supporting multi-year partitioned habit logs.
const int kDefaultMaxStorageEntryBytes = 512 * 1024;

const Set<String> _storageEnvelopeAllowedKeys = <String>{
  'schemaVersion',
  'updatedAtIso',
  'payload',
};

/// Categorizes low-level storage errors without brittle string matching.
enum StorageFailureKind {
  /// Raw bytes exceeded read cap, JSON failed to parse, or envelope was invalid.
  corrupted,

  /// Encoded payload exceeded [kDefaultMaxStorageEntryBytes] on write.
  capacityExceeded,

  /// Underlying platform storage read, write, delete, or key-list failure.
  ioFailure,
}

/// Versioned JSON envelope persisted under a storage key.
final class const StorageEnvelope({
  /// Positive integer schema version for forward/backward migrations.
  required final int schemaVersion,

  /// ISO-8601 UTC timestamp recording when the entry was last written.
  required final String updatedAtIso,

  /// JSON-compatible structured payload owned by the calling repository.
  required final Map<String, Object?> payload,
}) {
  /// Creates a [StorageEnvelope].
  this;

  /// Decodes a [StorageEnvelope] from a decoded JSON [map], rejecting extra or
  /// prototype-pollution keys and impossible ISO-8601 calendar dates.
  factory StorageEnvelope.fromJson(Map<String, Object?> map) {
    assertAllowedJsonKeys(
      map,
      _storageEnvelopeAllowedKeys,
      objectName: 'StorageEnvelope',
    );
    if (map
        case {
          'schemaVersion': final int schemaVersion,
          'updatedAtIso': final String updatedAtIso,
          'payload': final Map<Object?, Object?> rawPayload,
        }
        when schemaVersion >= 1 &&
            tryParseStrictIsoTimestamp(updatedAtIso) != null) {
      final Map<String, Object?> payload = <String, Object?>{};
      for (final MapEntry<Object?, Object?> entry in rawPayload.entries) {
        final Object? key = entry.key;
        if (key is! String) {
          throw const FormatException(
            'StorageEnvelope payload keys must be strings.',
          );
        }
        payload[key] = entry.value;
      }
      return StorageEnvelope(
        schemaVersion: schemaVersion,
        updatedAtIso: updatedAtIso,
        payload: Map<String, Object?>.unmodifiable(payload),
      );
    }
    throw const FormatException('Invalid StorageEnvelope JSON format.');
  }

  /// Serializes this envelope into a JSON-compatible map.
  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'updatedAtIso': updatedAtIso,
    'payload': payload,
  };
}

/// Platform-agnostic on-device persistence contract for versioned JSON entries.
///
/// Implementations must avoid `dart:io` so iOS, Android, macOS, and Web targets
/// share identical behavior.
abstract interface class LocalStorageService {
  /// Reads and decodes the [StorageEnvelope] stored at [key], or `null` when
  /// [key] has never been written.
  Future<Result<StorageEnvelope?>> readJson({required String key});

  /// Persists [payload] inside a versioned [StorageEnvelope] at [key].
  Future<Result<void>> writeJson({
    required String key,
    required int schemaVersion,
    required Map<String, Object?> payload,
  });

  /// Deletes the entry at [key] if present.
  Future<Result<void>> delete({required String key});

  /// Lists all stored keys, optionally filtered by [prefix].
  Future<Result<Set<String>>> listKeys({String prefix = ''});

  /// Copies the raw string currently stored at [sourceKey] into [backupKey]
  /// (if present) and deletes [sourceKey] atomically inside the FIFO write
  /// queue. Returns `true` if a raw entry existed and was quarantined.
  Future<Result<bool>> quarantineRawEntry({
    required String sourceKey,
    required String backupKey,
  });
}

/// Exception thrown when a storage read or write violates internal invariants
/// or encounters a platform storage failure.
final class StorageException implements Exception {
  /// Creates a [StorageException] with [message] and error [kind].
  const StorageException(
    this.message, {
    this.kind = StorageFailureKind.ioFailure,
  });

  /// Human-readable diagnostic description of the storage error.
  final String message;

  /// Typed failure classification for deterministic repository recovery.
  final StorageFailureKind kind;

  @override
  String toString() => 'StorageException(${kind.name}): $message';
}

/// Production [LocalStorageService] backed by [SharedPreferencesAsync].
///
/// Serializes mutations through an internal non-poisoning FIFO queue to prevent
/// overlapping read-modify-write races and enforces a raw UTF-8 byte ceiling
/// per key before parsing untrusted JSON.
final class SharedPreferencesLocalStorageService
    implements LocalStorageService {
  /// Creates a [SharedPreferencesLocalStorageService].
  SharedPreferencesLocalStorageService({
    SharedPreferencesAsync? preferences,
    this.maxEntryBytes = kDefaultMaxStorageEntryBytes,
    DateTime Function()? clock,
  }) : _preferences = preferences ?? SharedPreferencesAsync(),
       _clock = clock ?? DateTime.now;

  final SharedPreferencesAsync _preferences;
  final DateTime Function() _clock;

  /// Maximum allowed UTF-8 encoded size in bytes for a single stored entry.
  final int maxEntryBytes;

  Future<void> _writeQueueTail = Future<void>.value();

  @override
  Future<Result<StorageEnvelope?>> readJson({required String key}) async {
    if (key.trim().isEmpty) {
      return const Result<StorageEnvelope?>.error(
        StorageException('Storage key cannot be empty.'),
      );
    }

    try {
      // Wait for pending writes so reads observe the latest queued mutation.
      await _writeQueueTail;
      final String? raw = await _preferences.getString(key);
      if (raw == null) {
        return const Result<StorageEnvelope?>.ok(null);
      }

      return _decodeRawEnvelope(
        key: key,
        raw: raw,
        maxEntryBytes: maxEntryBytes,
      );
    } on TypeError catch (error) {
      // A non-string preference stored under a habit key indicates on-device
      // storage tampering or corruption.
      return Result<StorageEnvelope?>.error(
        StorageException(
          'Unexpected non-string entry at "$key": $error',
          kind: StorageFailureKind.corrupted,
        ),
      );
    } on Object catch (error) {
      return Result<StorageEnvelope?>.error(
        StorageException('Failed to read "$key": $error'),
      );
    }
  }

  @override
  Future<Result<void>> writeJson({
    required String key,
    required int schemaVersion,
    required Map<String, Object?> payload,
  }) {
    if (key.trim().isEmpty) {
      return Future<Result<void>>.value(
        const Result<void>.error(
          StorageException('Storage key cannot be empty.'),
        ),
      );
    }
    if (schemaVersion < 1) {
      return Future<Result<void>>.value(
        const Result<void>.error(
          StorageException('schemaVersion must be >= 1.'),
        ),
      );
    }

    return _enqueueMutation<void>(() async {
      final StorageEnvelope envelope = StorageEnvelope(
        schemaVersion: schemaVersion,
        updatedAtIso: _clock().toUtc().toIso8601String(),
        payload: payload,
      );
      final String encoded = jsonEncode(envelope.toJson());
      final int byteLength = encoded.length > maxEntryBytes
          ? encoded.length
          : utf8.encode(encoded).length;
      if (byteLength > maxEntryBytes) {
        return Result<void>.error(
          StorageException(
            'Entry "$key" ($byteLength bytes) exceeds the '
            '$maxEntryBytes-byte safety cap.',
            kind: StorageFailureKind.capacityExceeded,
          ),
        );
      }

      await _preferences.setString(key, encoded);
      return const Result<void>.ok(null);
    });
  }

  @override
  Future<Result<void>> delete({required String key}) {
    if (key.trim().isEmpty) {
      return Future<Result<void>>.value(
        const Result<void>.error(
          StorageException('Storage key cannot be empty.'),
        ),
      );
    }
    return _enqueueMutation<void>(() async {
      await _preferences.remove(key);
      return const Result<void>.ok(null);
    });
  }

  @override
  Future<Result<Set<String>>> listKeys({String prefix = ''}) async {
    try {
      await _writeQueueTail;
      final Set<String> allKeys = await _preferences.getKeys();
      if (prefix.isEmpty) {
        return Result<Set<String>>.ok(Set<String>.unmodifiable(allKeys));
      }
      final Set<String> filtered = allKeys
          .where((String k) => k.startsWith(prefix))
          .toSet();
      return Result<Set<String>>.ok(Set<String>.unmodifiable(filtered));
    } on Object catch (error) {
      return Result<Set<String>>.error(
        StorageException('Failed to list storage keys: $error'),
      );
    }
  }

  @override
  Future<Result<bool>> quarantineRawEntry({
    required String sourceKey,
    required String backupKey,
  }) {
    if (sourceKey.trim().isEmpty || backupKey.trim().isEmpty) {
      return Future<Result<bool>>.value(
        const Result<bool>.error(
          StorageException('Storage sourceKey and backupKey cannot be empty.'),
        ),
      );
    }
    return _enqueueMutation<bool>(() async {
      String? raw;
      try {
        raw = await _preferences.getString(sourceKey);
      } on TypeError {
        // Non-string corrupted preference cannot be read as UTF-8; remove it
        // cleanly so recovery succeeds.
        await _preferences.remove(sourceKey);
        return const Result<bool>.ok(false);
      }
      if (raw == null) {
        return const Result<bool>.ok(false);
      }
      final String boundedBackup = _truncateToUtf8Bytes(raw, maxEntryBytes);
      await _preferences.setString(backupKey, boundedBackup);
      await _preferences.remove(sourceKey);
      return const Result<bool>.ok(true);
    });
  }

  Future<Result<T>> _enqueueMutation<T>(
    Future<Result<T>> Function() operation,
  ) {
    final Completer<Result<T>> completer = Completer<Result<T>>();
    // Chain onto the previous write and catch all throwables (including Error)
    // so a single failed operation can never poison subsequent queued writes.
    _writeQueueTail = _writeQueueTail.then((_) async {
      try {
        final Result<T> result = await operation();
        completer.complete(result);
      } on Object catch (error) {
        completer.complete(
          Result<T>.error(StorageException('Storage write failed: $error')),
        );
      }
    });
    return completer.future;
  }
}

/// Deterministic in-memory [LocalStorageService] for unit and widget tests.
final class FakeLocalStorageService implements LocalStorageService {
  /// Creates a [FakeLocalStorageService] optionally seeded with [initialRaw].
  FakeLocalStorageService({
    Map<String, String> initialRaw = const <String, String>{},
    this.maxEntryBytes = kDefaultMaxStorageEntryBytes,
    this.shouldFailReads = false,
    this.shouldFailWrites = false,
    DateTime Function()? clock,
  }) : _entries = Map<String, Object?>.of(initialRaw),
       _clock = clock ?? DateTime.now;

  final Map<String, Object?> _entries;
  final DateTime Function() _clock;

  /// Maximum allowed UTF-8 encoded size in bytes for a single stored entry.
  final int maxEntryBytes;

  /// Forces read and key-listing operations to fail when `true`.
  bool shouldFailReads;

  /// Forces write, delete, and quarantine operations to fail when `true`.
  bool shouldFailWrites;

  /// Optional one-shot [Object] (including non-`Exception` [Error]) thrown on
  /// the next `writeJson` call to verify non-poisoning queue resilience.
  Object? nextWriteThrowable;

  /// Unmodifiable view of string entries currently stored in memory.
  Map<String, String> get rawEntries =>
      Map<String, String>.unmodifiable(<String, String>{
        for (final MapEntry<String, Object?> entry in _entries.entries)
          if (entry.value is String) entry.key: entry.value! as String,
      });

  /// Seeds or overwrites a raw string entry directly for corruption testing.
  void setRawEntry(String key, String raw) {
    _entries[key] = raw;
  }

  /// Seeds a non-string preference value (e.g., `int` or `bool`) to simulate
  /// platform preference type corruption (`TypeError` on `getString`).
  void setNonStringEntry(String key, Object value) {
    _entries[key] = value;
  }

  @override
  Future<Result<StorageEnvelope?>> readJson({required String key}) async {
    if (shouldFailReads) {
      return const Result<StorageEnvelope?>.error(
        StorageException('Simulated read failure.'),
      );
    }
    if (key.trim().isEmpty) {
      return const Result<StorageEnvelope?>.error(
        StorageException('Storage key cannot be empty.'),
      );
    }

    final Object? stored = _entries[key];
    if (stored == null) {
      return const Result<StorageEnvelope?>.ok(null);
    }
    if (stored is! String) {
      return Result<StorageEnvelope?>.error(
        StorageException(
          'Unexpected non-string entry at "$key".',
          kind: StorageFailureKind.corrupted,
        ),
      );
    }

    return _decodeRawEnvelope(
      key: key,
      raw: stored,
      maxEntryBytes: maxEntryBytes,
    );
  }

  @override
  Future<Result<void>> writeJson({
    required String key,
    required int schemaVersion,
    required Map<String, Object?> payload,
  }) async {
    final Object? throwable = nextWriteThrowable;
    if (throwable != null) {
      nextWriteThrowable = null;
      // Intentional throw for negative Error-handling tests.
      // ignore: only_throw_errors
      throw throwable;
    }
    if (shouldFailWrites) {
      return const Result<void>.error(
        StorageException('Simulated write failure.'),
      );
    }
    if (key.trim().isEmpty) {
      return const Result<void>.error(
        StorageException('Storage key cannot be empty.'),
      );
    }
    if (schemaVersion < 1) {
      return const Result<void>.error(
        StorageException('schemaVersion must be >= 1.'),
      );
    }

    final StorageEnvelope envelope = StorageEnvelope(
      schemaVersion: schemaVersion,
      updatedAtIso: _clock().toUtc().toIso8601String(),
      payload: payload,
    );
    final String encoded = jsonEncode(envelope.toJson());
    final int byteLength = encoded.length > maxEntryBytes
        ? encoded.length
        : utf8.encode(encoded).length;
    if (byteLength > maxEntryBytes) {
      return Result<void>.error(
        StorageException(
          'Entry "$key" ($byteLength bytes) exceeds the '
          '$maxEntryBytes-byte safety cap.',
          kind: StorageFailureKind.capacityExceeded,
        ),
      );
    }

    _entries[key] = encoded;
    return const Result<void>.ok(null);
  }

  @override
  Future<Result<void>> delete({required String key}) async {
    if (shouldFailWrites) {
      return const Result<void>.error(
        StorageException('Simulated delete failure.'),
      );
    }
    if (key.trim().isEmpty) {
      return const Result<void>.error(
        StorageException('Storage key cannot be empty.'),
      );
    }
    _entries.remove(key);
    return const Result<void>.ok(null);
  }

  @override
  Future<Result<Set<String>>> listKeys({String prefix = ''}) async {
    if (shouldFailReads) {
      return const Result<Set<String>>.error(
        StorageException('Simulated listKeys failure.'),
      );
    }
    final Set<String> keys = _entries.keys
        .where((String k) => prefix.isEmpty || k.startsWith(prefix))
        .toSet();
    return Result<Set<String>>.ok(Set<String>.unmodifiable(keys));
  }

  @override
  Future<Result<bool>> quarantineRawEntry({
    required String sourceKey,
    required String backupKey,
  }) async {
    if (shouldFailWrites) {
      return const Result<bool>.error(
        StorageException('Simulated quarantine failure.'),
      );
    }
    if (sourceKey.trim().isEmpty || backupKey.trim().isEmpty) {
      return const Result<bool>.error(
        StorageException('Storage sourceKey and backupKey cannot be empty.'),
      );
    }
    final Object? raw = _entries[sourceKey];
    if (raw == null) {
      return const Result<bool>.ok(false);
    }
    if (raw is! String) {
      _entries.remove(sourceKey);
      return const Result<bool>.ok(false);
    }
    _entries[backupKey] = _truncateToUtf8Bytes(raw, maxEntryBytes);
    _entries.remove(sourceKey);
    return const Result<bool>.ok(true);
  }
}

Result<StorageEnvelope?> _decodeRawEnvelope({
  required String key,
  required String raw,
  required int maxEntryBytes,
}) {
  // Fast O(1) UTF-16 code-unit ceiling check before allocating a UTF-8 buffer:
  // every UTF-16 code unit encodes to at least 1 UTF-8 byte.
  if (raw.length > maxEntryBytes) {
    return Result<StorageEnvelope?>.error(
      StorageException(
        'Stored entry "$key" (${raw.length} chars) exceeds the '
        '$maxEntryBytes-byte read cap.',
        kind: StorageFailureKind.corrupted,
      ),
    );
  }

  // Enforce the exact UTF-8 byte cap before jsonDecode to prevent parser
  // exhaustion on multi-byte payloads.
  final int rawBytes = utf8.encode(raw).length;
  if (rawBytes > maxEntryBytes) {
    return Result<StorageEnvelope?>.error(
      StorageException(
        'Stored entry "$key" ($rawBytes bytes) exceeds the '
        '$maxEntryBytes-byte read cap.',
        kind: StorageFailureKind.corrupted,
      ),
    );
  }

  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map<Object?, Object?>) {
      return Result<StorageEnvelope?>.error(
        StorageException(
          'Stored value for "$key" is not a JSON object.',
          kind: StorageFailureKind.corrupted,
        ),
      );
    }

    final Map<String, Object?> stringKeyed = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in decoded.entries) {
      final Object? entryKey = entry.key;
      if (entryKey is! String) {
        return Result<StorageEnvelope?>.error(
          StorageException(
            'Stored JSON for "$key" has non-string keys.',
            kind: StorageFailureKind.corrupted,
          ),
        );
      }
      stringKeyed[entryKey] = entry.value;
    }

    return Result<StorageEnvelope?>.ok(StorageEnvelope.fromJson(stringKeyed));
  } on Object catch (error) {
    // Catch both FormatException and Error (e.g., StackOverflowError from
    // deeply nested JSON) so untrusted local data can never crash startup.
    return Result<StorageEnvelope?>.error(
      StorageException(
        'Corrupt JSON at "$key": $error',
        kind: StorageFailureKind.corrupted,
      ),
    );
  }
}

String _truncateToUtf8Bytes(String input, int maxBytes) {
  if (maxBytes <= 0) {
    return '';
  }
  String candidate = input;
  if (candidate.length > maxBytes) {
    int cut = maxBytes;
    // Avoid splitting a leading UTF-16 high surrogate at the prefix boundary.
    if (cut > 0 && (candidate.codeUnitAt(cut - 1) & 0xFC00) == 0xD800) {
      cut -= 1;
    }
    candidate = candidate.substring(0, cut);
  }

  final List<int> encoded = utf8.encode(candidate);
  if (encoded.length <= maxBytes) {
    return candidate;
  }
  // Back off from any split multi-byte UTF-8 continuation bytes so decoding
  // never fails or injects invalid code units.
  int end = maxBytes;
  while (end > 0 && (encoded[end] & 0xC0) == 0x80) {
    end -= 1;
  }
  return utf8.decode(encoded.sublist(0, end), allowMalformed: true);
}
