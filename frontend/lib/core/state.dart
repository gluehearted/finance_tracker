import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api.dart';
import 'models.dart';

const configuredUrl = String.fromEnvironment('API_BASE_URL');
final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    baseUrl: configuredUrl.isEmpty ? ApiClient.defaultUrl() : configuredUrl,
  ),
);
final appProvider = NotifierProvider<AppController, AppData>(AppController.new);

class AppData {
  final bool booting, loading, hideBalance, online;
  final Json? profile, summary, report;
  final List<Wallet> wallets;
  final List<Category> categories;
  final List<Entry> history, recent;
  final int totalPages;
  final String? error;
  final DateTime? syncedAt;
  final PendingMutation? pending;
  const AppData({
    this.booting = false,
    this.online = true,
    this.loading = false,
    this.hideBalance = false,
    this.profile,
    this.summary,
    this.report,
    this.wallets = const [],
    this.categories = const [],
    this.history = const [],
    this.recent = const [],
    this.totalPages = 1,
    this.error,
    this.syncedAt,
    this.pending,
  });
  AppData copy({
    bool? booting,
    bool? online,
    bool? loading,
    bool? hideBalance,
    Json? profile,
    Json? summary,
    Json? report,
    List<Wallet>? wallets,
    List<Category>? categories,
    List<Entry>? history,
    List<Entry>? recent,
    int? totalPages,
    String? error,
    DateTime? syncedAt,
    PendingMutation? pending,
    bool clearPending = false,
  }) => AppData(
    booting: booting ?? this.booting,
    online: online ?? this.online,
    loading: loading ?? this.loading,
    hideBalance: hideBalance ?? this.hideBalance,
    profile: profile ?? this.profile,
    summary: summary ?? this.summary,
    report: report ?? this.report,
    wallets: wallets ?? this.wallets,
    categories: categories ?? this.categories,
    history: history ?? this.history,
    recent: recent ?? this.recent,
    totalPages: totalPages ?? this.totalPages,
    error: error,
    syncedAt: syncedAt ?? this.syncedAt,
    pending: clearPending ? null : pending ?? this.pending,
  );
}

class AppController extends Notifier<AppData> {
  late ApiClient api;
  int _epoch = 0;
  Future<void>? _fetching;
  String period = 'current_month';
  String? reportWallet;
  HistoryFilter filter = const HistoryFilter();
  @override
  AppData build() {
    api = ref.read(apiProvider);
    api.onSessionExpired = () => expire();
    Future.microtask(restore);
    ref.onDispose(() => api.onSessionExpired = null);
    return const AppData(booting: true);
  }

  void expire() {
    ++_epoch;
    state = AppData(
      error: state.pending != null
          ? 'Sesi berakhir. Ada simpanan belum terkonfirmasi; periksa riwayat setelah masuk kembali sebelum mencatat ulang.'
          : 'Sesi berakhir. Silakan masuk kembali.',
    );
  }

  Future<void> restore() async {
    try {
      await api.restore();
      if (!api.hasSession) {
        state = const AppData();
        return;
      }
      await _validate();
    } catch (e) {
      state = state.copy(booting: false, loading: false, error: e.toString());
    }
  }

  Future<void> _validate() async {
    final epoch = ++_epoch;
    final profile = (await api.request('/users/me'))['data'] as Json;
    final pending = await api.pending();
    final hidden = await api.vault.read('hidden_${profile['id']}') == 'true';
    if (epoch != _epoch) return;
    state = AppData(profile: profile, pending: pending, hideBalance: hidden);
    await refresh();
  }

  Future<void> login(String email, String password) async {
    state = state.copy(loading: true);
    try {
      await api.login(email, password);
      await _validate();
    } catch (e) {
      state = state.copy(booting: false, loading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> refresh({bool force = false}) async {
    if (state.profile == null) return;
    if (_fetching != null) {
      if (!force) return _fetching;
      await _fetching;
      return refresh();
    }
    final task = _load();
    _fetching = task;
    try {
      await task;
    } finally {
      if (identical(_fetching, task)) _fetching = null;
    }
  }

  Future<void> _load() async {
    final epoch = _epoch, selection = '$period|$reportWallet|${filter.query}';
    state = state.copy(loading: true);
    try {
      final results = await Future.wait([
        api.request('/wallets', query: {'include_archived': true}),
        api.request('/categories', query: {'include_archived': true}),
        api.request('/dashboard/summary', query: {'period': period}),
        api.request('/transactions', query: filter.query),
        api.request(
          '/reports/category-breakdown',
          query: {
            'period': period,
            if (reportWallet != null) 'wallet_id': reportWallet,
          },
        ),
        api.request('/transactions', query: {'limit': 5}),
      ]);
      final pending = await api.pending();
      if (epoch != _epoch ||
          selection != '$period|$reportWallet|${filter.query}') {
        return;
      }
      final pages = results[3]['data']['pagination']['total_pages'] as int;
      state = state.copy(
        loading: false,
        online: true,
        wallets: (results[0]['data']['wallets'] as List? ?? [])
            .map((j) => Wallet.fromJson(j))
            .toList(),
        categories: (results[1]['data']['categories'] as List? ?? [])
            .map((j) => Category.fromJson(j))
            .toList(),
        summary: Map<String, dynamic>.from(results[2]['data']),
        history: (results[3]['data']['items'] as List? ?? [])
            .map((j) => Entry.fromJson(j))
            .toList(),
        totalPages: pages,
        report: Map<String, dynamic>.from(results[4]['data']),
        recent: (results[5]['data']['items'] as List? ?? [])
            .map((j) => Entry.fromJson(j))
            .toList(),
        syncedAt: DateTime.now(),
        pending: pending,
        clearPending: pending == null,
      );
    } catch (e) {
      if (epoch == _epoch) {
        state = state.copy(loading: false, online: false, error: e.toString());
      }
    }
  }

  Future<dynamic> mutate(
    String path,
    Json payload, {
    PendingMutation? retry,
  }) async {
    final epoch = _epoch;
    try {
      final result = await api.mutate(path, payload, retry: retry);
      if (epoch == _epoch) {
        state = state.copy(clearPending: true);
        await refresh(force: true);
      }
      return result;
    } catch (e) {
      if (epoch == _epoch) {
        final pending = await api.pending();
        state = state.copy(
          error: e.toString(),
          pending: pending,
          clearPending: pending == null,
        );
      }
      rethrow;
    }
  }

  Future<void> retryPending() async {
    final p = state.pending;
    if (p != null) await mutate(p.path, p.payload, retry: p);
  }

  Future<void> metadata(
    String path, {
    String method = 'POST',
    Json? data,
  }) async {
    await api.request(path, method: method, data: data ?? {});
    await refresh(force: true);
  }

  Future<void> setFilters({
    HistoryFilter? history,
    String? selectedPeriod,
    String? wallet,
    bool clearWallet = false,
  }) async {
    if (history != null) {
      filter = history;
    }
    if (selectedPeriod != null) {
      period = selectedPeriod;
    }
    if (clearWallet) {
      reportWallet = null;
    } else if (wallet != null) {
      reportWallet = wallet;
    }
    await refresh(force: true);
  }

  Future<void> toggleHidden() async {
    final hidden = !state.hideBalance;
    state = state.copy(hideBalance: hidden);
    await api.vault.write('hidden_${api.accountId}', hidden.toString());
  }

  Future<bool> logout() async {
    final unresolved = await api.logout();
    ++_epoch;
    filter = const HistoryFilter();
    period = 'current_month';
    reportWallet = null;
    state = const AppData();
    return unresolved;
  }
}
