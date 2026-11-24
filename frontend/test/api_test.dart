import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/api.dart';
import 'package:frontend/core/models.dart';

class MemoryVault implements Vault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class FakeAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) handler;
  FakeAdapter(this.handler);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) => handler(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody response(dynamic data, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
Future<ApiClient> client(
  MemoryVault vault,
  Future<ResponseBody> Function(RequestOptions) handler,
) async {
  vault.values['session'] ??= jsonEncode({
    'user_id': 'account-a',
    'access_token': 'old-access',
    'refresh_token': 'refresh',
  });
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
  dio.httpClientAdapter = FakeAdapter(handler);
  final api = ApiClient(baseUrl: dio.options.baseUrl, vault: vault, dio: dio);
  await api.restore();
  return api;
}

void main() {
  test(
    'parallel 401 responses share one refresh and retry with the rotated token',
    () async {
      final vault = MemoryVault();
      var refreshes = 0;
      final api = await client(vault, (options) async {
        if (options.path == '/auth/refresh') {
          refreshes++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return response({
            'data': {
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
            },
          });
        }
        if (options.headers['Authorization'] == 'Bearer old-access') {
          return response({
            'error': {'message': 'expired'},
          }, status: 401);
        }
        expect(options.headers['Authorization'], 'Bearer new-access');
        return response({
          'data': {'ok': true},
        });
      });
      await Future.wait(List.generate(8, (_) => api.request('/users/me')));
      expect(refreshes, 1);
      expect(
        jsonDecode(vault.values['session']!)['refresh_token'],
        'new-refresh',
      );
    },
  );
  test(
    'unknown result survives restart with the exact original key and frozen payload',
    () async {
      final vault = MemoryVault();
      String? key;
      Json? original;
      var calls = 0;
      Future<ResponseBody> handler(RequestOptions options) async {
        calls++;
        if (calls == 1) {
          key = options.headers['Idempotency-Key'];
          original = Map<String, dynamic>.from(options.data);
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
          );
        }
        expect(options.headers['Idempotency-Key'], key);
        expect(options.data, original);
        return response({
          'data': {'id': 'only-entry'},
        });
      }

      final api = await client(vault, handler);
      await expectLater(
        api.mutate('/transactions', {
          'amount': 35000,
          'transaction_at': '2026-11-24T00:00:00.000Z',
        }),
        throwsA(
          isA<ApiFailure>().having((e) => e.unconfirmed, 'unconfirmed', true),
        ),
      );
      expect(await api.pending(), isNotNull);
      final restarted = await client(vault, handler);
      final pending = await restarted.pending();
      final result = await restarted.mutate('/ignored', {
        'amount': 99999,
      }, retry: pending);
      expect(result['data']['id'], 'only-entry');
      expect(await restarted.pending(), isNull);
    },
  );
  test('login errors are shown in Indonesian', () async {
    final api = await client(
      MemoryVault(),
      (_) async => response({
        'error': {'message': 'Invalid email or password'},
      }, status: 401),
    );
    await expectLater(
      api.request('/auth/login', method: 'POST', auth: false, data: {}),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.message,
          'message',
          'Email alias atau kata sandi tidak sesuai.',
        ),
      ),
    );
  });
  test(
    'definitive validation error clears attempt and exposes server message',
    () async {
      final vault = MemoryVault();
      final api = await client(
        vault,
        (_) async => response({
          'error': {'message': 'saldo dompet tidak cukup'},
        }, status: 422),
      );
      await expectLater(
        api.mutate('/transactions', {'amount': 10}),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'message',
            'saldo dompet tidak cukup',
          ),
        ),
      );
      expect(await api.pending(), isNull);
    },
  );
  test(
    'pending mutation is account scoped and logout clears local state',
    () async {
      final vault = MemoryVault();
      final api = await client(vault, (_) async => response({'success': true}));
      vault.values['pending_account-b'] = jsonEncode(
        PendingMutation(
          key: 'other',
          path: '/transactions',
          payload: {'amount': 1},
        ).toJson(),
      );
      expect(await api.pending(), isNull);
      await api.logout();
      expect(api.hasSession, false);
      expect(vault.values['session'], isNull);
      expect(vault.values['pending_account-b'], isNotNull);
    },
  );
  test(
    'an invalid refresh removes credentials and signals expiry once',
    () async {
      final vault = MemoryVault();
      final api = await client(
        vault,
        (_) async => response({
          'error': {'message': 'expired'},
        }, status: 401),
      );
      var expired = 0;
      api.onSessionExpired = () => expired++;
      await expectLater(
        api.request('/users/me'),
        throwsA(
          isA<ApiFailure>().having((e) => e.sessionExpired, 'expired', true),
        ),
      );
      expect(api.hasSession, false);
      expect(vault.values['session'], isNull);
      expect(expired, 1);
    },
  );
  test(
    'duplicate save taps cannot create different operations concurrently',
    () async {
      final vault = MemoryVault(), committed = Completer<ResponseBody>();
      var count = 0;
      final api = await client(vault, (_) async {
        count++;
        return committed.future;
      });
      final first = api.mutate('/wallets', {'name': 'BCA'});
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        api.mutate('/wallets', {'name': 'GoPay'}),
        throwsA(isA<ApiFailure>()),
      );
      committed.complete(
        response({
          'data': {'id': 'wallet'},
        }),
      );
      await first;
      expect(count, 1);
    },
  );
}
