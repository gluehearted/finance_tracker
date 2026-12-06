import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';
import 'models.dart';

class ApiFailure implements Exception {
  final String message;
  final bool unconfirmed, sessionExpired;
  final int? status;
  final Object? details;
  ApiFailure(
    this.message, {
    this.unconfirmed = false,
    this.sessionExpired = false,
    this.status,
    this.details,
  });
  @override
  String toString() => message;
}

abstract class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureVault implements Vault {
  final FlutterSecureStorage storage = const FlutterSecureStorage(
    // Ad hoc macOS builds use the login Keychain with a separate service.
    mOptions: kReleaseMode
        ? MacOsOptions.defaultOptions
        : MacOsOptions(
            accountName: 'id.kucingkeuangan.personal.development',
            useDataProtectionKeyChain: false,
          ),
  );
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => storage.delete(key: key);
}

class ApiClient {
  final Dio dio;
  final Vault vault;
  Json? _session;
  int _generation = 0;
  (int, Future<void>)? _refreshing;
  Future<void> _storageTail = Future.value();
  bool _saving = false;
  Future<T> _io<T>(Future<T> Function() action) {
    final task = _storageTail.then((_) => action());
    _storageTail = task.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return task;
  }

  void Function()? onSessionExpired;
  ApiClient({required String baseUrl, Vault? vault, Dio? dio})
    : vault = vault ?? SecureVault(),
      dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 10),
            ),
          );
  String? get accountId => _session?['user_id'];
  bool get hasSession => _session != null;
  Future<void> restore() async {
    final raw = await vault.read('session');
    if (raw != null) {
      try {
        _session = Map<String, dynamic>.from(jsonDecode(raw));
      } catch (_) {
        await clear();
      }
    }
  }

  Future<void> login(String email, String password) async {
    final generation = ++_generation;
    final r = await request(
      '/auth/login',
      method: 'POST',
      data: {'email': email.trim(), 'password': password},
      auth: false,
    );
    if (generation != _generation) return;
    _session = Map<String, dynamic>.from(r['data']);
    try {
      final profile = (await request('/users/me'))['data'] as Json;
      if (generation != _generation) return;
      _session!['user_id'] = profile['id'];
      await _io(() async {
        if (generation == _generation) {
          await vault.write('session', jsonEncode(_session));
        }
      });
    } catch (_) {
      await clear();
      rethrow;
    }
  }

  Future<void> _refresh() async {
    final existing = _refreshing;
    if (existing != null && existing.$1 == _generation) return existing.$2;
    final task = _rotate();
    _refreshing = (_generation, task);
    try {
      await task;
    } finally {
      if (identical(_refreshing?.$2, task)) _refreshing = null;
    }
  }

  Future<void> _rotate() async {
    final generation = _generation, old = _session;
    if (old == null) {
      throw ApiFailure(
        'Sesi berakhir. Silakan masuk kembali.',
        sessionExpired: true,
      );
    }
    try {
      final response = await dio.post(
        '/auth/refresh',
        data: {'refresh_token': old['refresh_token']},
      );
      if (generation != _generation) {
        throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
      }
      final next = Map<String, dynamic>.from(response.data['data']);
      next['user_id'] = old['user_id'];
      await _io(() async {
        if (generation == _generation) {
          await vault.write('session', jsonEncode(next));
        }
      });
      if (generation == _generation) _session = next;
    } on DioException catch (e) {
      if (generation != _generation) {
        throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
      }
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        await clear();
        onSessionExpired?.call();
        throw ApiFailure(
          'Sesi berakhir. Silakan masuk kembali.',
          sessionExpired: true,
        );
      }
      throw ApiFailure('Tidak dapat memperbarui sesi. Periksa koneksi.');
    }
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    String? key,
    ResponseType? responseType,
  }) async {
    final generation = _generation;
    final usedAccess = _session?['access_token'];
    Future<Response<dynamic>> send() => dio.request(
      path,
      data: data,
      queryParameters: query,
      options: Options(
        method: method,
        responseType: responseType,
        headers: {
          if (auth && _session != null)
            'Authorization': 'Bearer ${_session!['access_token']}',
          if (key != null) 'Idempotency-Key': key,
        },
      ),
    );
    try {
      return (await send()).data;
    } on DioException catch (e) {
      if (auth && e.response?.statusCode == 401 && _session != null) {
        final body = e.response?.data;
        if (body is ResponseBody) await body.stream.listen(null).cancel();
        if (generation != _generation) {
          throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
        }
        if (usedAccess == _session?['access_token']) await _refresh();
        if (generation != _generation) {
          throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
        }
        try {
          return (await send()).data;
        } on DioException catch (retry) {
          if (retry.response?.statusCode == 401) {
            final body = retry.response?.data;
            if (body is ResponseBody) await body.stream.listen(null).cancel();
            if (generation != _generation) {
              throw ApiFailure('Sesi telah berubah.', sessionExpired: true);
            }
            await clear();
            onSessionExpired?.call();
            throw ApiFailure('Sesi berakhir.', sessionExpired: true);
          }
          throw await _failure(retry);
        }
      }
      throw await _failure(e);
    }
  }

  Future<ApiFailure> _failure(DioException e) async {
    final status = e.response?.statusCode;
    dynamic body = e.response?.data;
    if (body is ResponseBody) {
      final response = body;
      try {
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > 65536) break;
          bytes.add(chunk);
        }
        body = jsonDecode(utf8.decode(bytes.takeBytes()));
      } catch (_) {
        body = null;
      }
    }
    final message = body is Map
        ? (body['error']?['message'] ?? body['message'])?.toString()
        : null;
    return ApiFailure(
      _localizedErrors[message] ??
          message ??
          'Tidak dapat terhubung. Periksa koneksi dan coba lagi.',
      unconfirmed: status == null || status >= 500,
      status: status,
      details: body is Map && body['error'] is Map
          ? body['error']['details']
          : null,
    );
  }

  Future<PendingMutation?> pending() async {
    final id = accountId;
    if (id == null) return null;
    final raw = await vault.read('pending_$id');
    return raw == null
        ? null
        : PendingMutation.fromJson(Map<String, dynamic>.from(jsonDecode(raw)));
  }

  Future<dynamic> mutate(
    String path,
    Json payload, {
    PendingMutation? retry,
  }) async {
    if (_saving) throw ApiFailure('Penyimpanan sedang berlangsung.');
    _saving = true;
    try {
      return await _mutate(path, payload, retry: retry);
    } finally {
      _saving = false;
    }
  }

  Future<dynamic> _mutate(
    String path,
    Json payload, {
    PendingMutation? retry,
  }) async {
    final id = accountId;
    if (id == null) {
      throw ApiFailure('Silakan masuk kembali.', sessionExpired: true);
    }
    final generation = _generation;
    if (retry == null && await pending() != null) {
      throw ApiFailure(
        'Selesaikan simpanan yang belum terkonfirmasi terlebih dahulu.',
        unconfirmed: true,
      );
    }
    final operation =
        retry ??
        PendingMutation(
          key: const Uuid().v4(),
          path: path,
          payload: Map<String, dynamic>.from(payload),
        );
    await _io(() async {
      if (generation == _generation) {
        await vault.write('pending_$id', jsonEncode(operation.toJson()));
      }
    });
    if (generation != _generation) {
      throw ApiFailure('Sesi berubah.', sessionExpired: true);
    }
    try {
      final result = await request(
        operation.path,
        method: 'POST',
        data: operation.payload,
        key: operation.key,
      );
      await _io(() => vault.delete('pending_$id'));
      if (generation != _generation) {
        throw ApiFailure('Sesi berubah.', sessionExpired: true);
      }
      return result;
    } on ApiFailure catch (e) {
      if (!e.unconfirmed && !e.sessionExpired) {
        await _io(() => vault.delete('pending_$id'));
      }
      if (e.unconfirmed) {
        throw ApiFailure(
          'Simpanan belum terkonfirmasi. Ulangi dengan isian yang sama melalui tombol Coba lagi.',
          unconfirmed: true,
        );
      }
      rethrow;
    }
  }

  Future<bool> logout() async {
    final unresolved = await pending() != null;
    await request('/auth/logout', method: 'POST', data: {});
    await clear();
    return unresolved;
  }

  Future<void> clear() async {
    final id = accountId;
    ++_generation;
    _session = null;
    await _io(() async {
      await vault.delete('session');
      if (id != null) await vault.delete('pending_$id');
    });
  }

  static String defaultUrl() => defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:8080/api/v1'
      : 'http://localhost:8080/api/v1';
}

const _localizedErrors = <String, String>{
  'Invalid email or password': 'Email alias atau kata sandi tidak sesuai.',
  'Email already registered': 'Email alias sudah terdaftar.',
  'Validation failed': 'Periksa kembali isian formulir.',
  'Internal server error':
      'Server belum dapat memproses permintaan. Coba lagi.',
  'Category with this name already exists for this type':
      'Nama kategori sudah dipakai untuk jenis ini.',
  'Category name already exists for this type':
      'Nama kategori sudah dipakai untuk jenis ini.',
  'Cannot modify system category': 'Kategori sistem dikelola aplikasi.',
  'Cannot archive system category': 'Kategori sistem tidak dapat diarsipkan.',
  'Authentication required': 'Silakan masuk kembali.',
  'Wallet not found': 'Dompet tidak ditemukan.',
  'User not found': 'Akun tidak ditemukan.',
  'password must be at least 8 characters long':
      'Kata sandi minimal 8 karakter.',
  'password must contain at least one uppercase letter':
      'Kata sandi perlu huruf besar.',
  'password must contain at least one lowercase letter':
      'Kata sandi perlu huruf kecil.',
  'password must contain at least one number': 'Kata sandi perlu angka.',
};
