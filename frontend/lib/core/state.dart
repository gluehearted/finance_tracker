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

enum AppTab { home, wallets, history, reports }

enum _Section { wallets, categories, summary, recent, history, report }

class AppData {
  final bool booting, loading, hideBalance, online;
  final AppTab tab;
  final bool ready, walletsFresh, cursorHistory, hasMoreHistory;
  final Json? profile, summary, report;
  final List<Wallet> wallets;
  final List<Category> categories;
  final List<Entry> history, recent;
  final int totalPages;
  final String? error;
  final DateTime? syncedAt;
  final PendingMutation? pending;
  const AppData({
    this.tab = AppTab.home,
    this.ready = false,
    this.walletsFresh = false,
    this.cursorHistory = false,
    this.hasMoreHistory = false,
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
    AppTab? tab,
    bool? ready,
    bool? walletsFresh,
    bool? cursorHistory,
    bool? hasMoreHistory,
    bool clearSummary = false,
    bool clearReport = false,
    bool clearSyncedAt = false,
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
    tab: tab ?? this.tab,
    ready: ready ?? this.ready,
    walletsFresh: walletsFresh ?? this.walletsFresh,
    cursorHistory: cursorHistory ?? this.cursorHistory,
    hasMoreHistory: hasMoreHistory ?? this.hasMoreHistory,
    booting: booting ?? this.booting,
    online: online ?? this.online,
    loading: loading ?? this.loading,
    hideBalance: hideBalance ?? this.hideBalance,
    profile: profile ?? this.profile,
    summary: clearSummary ? null : summary ?? this.summary,
    report: clearReport ? null : report ?? this.report,
    wallets: wallets ?? this.wallets,
    categories: categories ?? this.categories,
    history: history ?? this.history,
    recent: recent ?? this.recent,
    totalPages: totalPages ?? this.totalPages,
    error: error,
    syncedAt: clearSyncedAt ? null : syncedAt ?? this.syncedAt,
    pending: clearPending ? null : pending ?? this.pending,
  );
}

class AppController extends Notifier<AppData> {
  late ApiClient api;
  int _epoch = 0;
  final _versions = <_Section, int>{};
  final _snapshots = <_Section, DateTime>{};
  final _errors = <_Section, String>{};
  final _loads = <(_Section, String), (int, Future<void>)>{};
  final _historyCursors = <String>[];
  String? _nextCursor;
  static const _catalogLifetime = Duration(minutes: 1);
  String period = 'current_month';
  String? reportWallet;
  HistoryFilter filter = const HistoryFilter();
  @override
  AppData build() {
    api = ref.read(apiProvider);
    api.onSessionExpired = () => expire();
    Future.microtask(restore);
    ref.onDispose(() {
      ++_epoch;
      api.onSessionExpired = null;
    });
    return const AppData(booting: true);
  }

  void _clearAccount() {
    ++_epoch;
    _versions.clear();
    _snapshots.clear();
    _errors.clear();
    _loads.clear();
    _historyCursors.clear();
    _nextCursor = null;
    filter = const HistoryFilter();
    period = 'current_month';
    reportWallet = null;
  }

  void expire() {
    _clearAccount();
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
    _clearAccount();
    final epoch = _epoch;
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

  _Section get _primary => switch (state.tab) {
    AppTab.home => _Section.summary,
    AppTab.wallets => _Section.wallets,
    AppTab.history => _Section.history,
    AppTab.reports => _Section.report,
  };

  List<_Section> get _activeSections => switch (state.tab) {
    AppTab.home => [_Section.wallets, _Section.summary, _Section.recent],
    AppTab.wallets => [_Section.wallets],
    AppTab.history => [_Section.history, _Section.wallets, _Section.categories],
    AppTab.reports => [_Section.report, _Section.wallets],
  };

  void _updateStatus() {
    final active = _activeSections;
    final error = active
        .map((section) => _errors[section])
        .nonNulls
        .firstOrNull;
    final primary = _primary;
    state = state.copy(
      loading: _loads.keys.any((key) => active.contains(key.$1)),
      ready: _snapshots.containsKey(primary),
      syncedAt: _snapshots[primary],
      clearSyncedAt: !_snapshots.containsKey(primary),
      walletsFresh:
          _snapshots.containsKey(_Section.wallets) &&
          !_errors.containsKey(_Section.wallets),
      online: !_errors.containsKey(_Section.wallets),
      error: error,
    );
  }

  Future<void> selectTab(AppTab tab) {
    state = state.copy(tab: tab);
    _updateStatus();
    return _refreshActive();
  }

  Future<void> refresh({bool force = false}) {
    if (force && state.tab == AppTab.history && filter.page != 1) {
      _setHistoryPage(1);
    }
    return _refreshActive(reloadCatalog: force);
  }

  Future<void> _refreshActive({bool reloadCatalog = false}) async {
    if (state.profile == null) return;
    await Future.wait([
      for (final part in _activeSections)
        if (part != _Section.categories || reloadCatalog || _catalogStale(part))
          if (part != _Section.wallets ||
              state.tab == AppTab.home ||
              state.tab == AppTab.wallets ||
              reloadCatalog ||
              _catalogStale(part))
            _load(part),
    ]);
  }

  bool _catalogStale(_Section part) {
    final time = _snapshots[part];
    return time == null || DateTime.now().difference(time) >= _catalogLifetime;
  }

  Future<void> loadCategories() => _catalogStale(_Section.categories)
      ? _load(_Section.categories)
      : Future.value();

  Future<void> prepareTransaction({bool force = false}) async {
    final walletTime = _snapshots[_Section.wallets];
    await Future.wait([
      if (force ||
          !state.walletsFresh ||
          walletTime == null ||
          DateTime.now().difference(walletTime) >= const Duration(seconds: 15))
        _load(_Section.wallets),
      if (force) _load(_Section.categories) else loadCategories(),
    ]);
  }

  Future<void> _load(_Section section) async {
    if (state.profile == null) return;
    final epoch = _epoch;
    final version = _versions[section] ?? 0;
    final cursor = _historyCursors.lastOrNull;
    final query = switch (section) {
      _Section.wallets ||
      _Section.categories => <String, dynamic>{'include_archived': true},
      _Section.summary => <String, dynamic>{'period': period},
      _Section.report => <String, dynamic>{
        'period': period,
        if (reportWallet != null) 'wallet_id': reportWallet,
      },
      _Section.recent => <String, dynamic>{'limit': 5},
      _Section.history => filter.query,
    };
    final loadKey = (
      section,
      section == _Section.history ? '$query|$cursor' : '$query',
    );
    final running = _loads[loadKey];
    bool current() => epoch == _epoch && version == (_versions[section] ?? 0);
    if (running != null) {
      await running.$2;
      if (running.$1 != version && current()) await _load(section);
      return;
    }

    final task = _loadSection(section, query, cursor, current);
    _loads[loadKey] = (version, task);
    _updateStatus();
    try {
      await task;
    } finally {
      if (epoch == _epoch) {
        _loads.remove(loadKey);
        _updateStatus();
      }
    }
  }

  Future<Json> _recent(Json query) async {
    try {
      return (await api.request('/transactions/recent', query: query))['data'];
    } on ApiFailure catch (e) {
      // An older Gin backend treats "recent" as an invalid transaction ID.
      if (e.status != 404 &&
          !(e.status == 400 && e.details == 'ID harus UUID yang valid')) {
        rethrow;
      }
      return (await api.request('/transactions', query: query))['data'];
    }
  }

  Future<void> _loadSection(
    _Section section,
    Json query,
    String? cursor,
    bool Function() current,
  ) async {
    try {
      final path = switch (section) {
        _Section.wallets => '/wallets',
        _Section.categories => '/categories',
        _Section.summary => '/dashboard/summary',
        _Section.report => '/reports/category-breakdown',
        _Section.recent => '/transactions/recent',
        _Section.history => '/transactions',
      };
      final historyQuery = {...query}
        ..remove('page')
        ..['pagination'] = 'cursor'
        ..addAll({if (cursor != null) 'cursor': cursor});
      final Json result;
      if (section == _Section.recent) {
        result = await _recent(query);
      } else {
        final response = await api.request(
          path,
          query:
              section == _Section.history &&
                  (cursor != null || query['page'] == 1)
              ? historyQuery
              : query,
        );
        result = response['data'];
      }
      if (!current()) return;

      List<Entry> entries() => (result['items'] as List? ?? [])
          .map((item) => Entry.fromJson(item))
          .toList();

      state = switch (section) {
        _Section.wallets => state.copy(
          wallets: (result['wallets'] as List)
              .map((item) => Wallet.fromJson(item))
              .toList(),
        ),
        _Section.categories => state.copy(
          categories: (result['categories'] as List)
              .map((item) => Category.fromJson(item))
              .toList(),
        ),
        _Section.summary => state.copy(summary: result),
        _Section.report => state.copy(report: result),
        _Section.recent => state.copy(recent: entries()),
        _Section.history => state.copy(
          history: entries(),
          cursorHistory: result.containsKey('has_more'),
          hasMoreHistory: result['has_more'] == true,
          totalPages: result['pagination']?['total_pages'] as int? ?? 1,
        ),
      };
      if (section == _Section.history) {
        _nextCursor = result['next_cursor'] as String?;
      }
      _errors.remove(section);
      _snapshots[section] = DateTime.now();
    } catch (e) {
      if (current()) _errors[section] = e.toString();
    }
  }

  void _invalidate(Iterable<_Section> sections, {bool discard = false}) {
    for (final section in sections) {
      _versions.update(section, (value) => value + 1, ifAbsent: () => 1);
      _errors.remove(section);
      if (discard) _snapshots.remove(section);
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
        _invalidate(
          _Section.values.where((part) => part != _Section.categories),
        );
        _snapshots.remove(_Section.wallets);
        state = state.copy(clearPending: true, walletsFresh: false);
        unawaited(_refreshAfterWrite());
      }
      return result;
    } catch (e) {
      if (epoch == _epoch) {
        final pending = await api.pending();
        if (epoch != _epoch) rethrow;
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
    final epoch = _epoch;
    await api.request(path, method: method, data: data ?? {});
    if (epoch != _epoch) return;
    if (path.startsWith('/categories')) {
      _invalidate([
        _Section.categories,
        _Section.recent,
        _Section.history,
        _Section.report,
      ]);
      _snapshots.remove(_Section.categories);
      await Future.wait([loadCategories(), _refreshActive()]);
    } else {
      _invalidate(_Section.values.where((part) => part != _Section.categories));
      _snapshots.remove(_Section.wallets);
      await _refreshAfterWrite();
    }
  }

  Future<void> _refreshAfterWrite() async {
    await _refreshActive();
  }

  void _setHistoryPage(int page) {
    filter = HistoryFilter(
      walletId: filter.walletId,
      categoryId: filter.categoryId,
      type: filter.type,
      start: filter.start,
      end: filter.end,
      page: page,
    );
    if (page <= _historyCursors.length) {
      _historyCursors.removeRange(page - 1, _historyCursors.length);
    }
    _nextCursor = null;
    _invalidate([_Section.history], discard: true);
    state = state.copy(history: const [], ready: false, hasMoreHistory: false);
  }

  Future<void> moveHistory({required bool next}) async {
    if (next && state.cursorHistory) {
      final cursor = _nextCursor;
      if (cursor == null) return;
      _historyCursors.add(cursor);
    }
    _setHistoryPage(filter.page + (next ? 1 : -1));
    await _load(_Section.history);
  }

  Future<void> setFilters({
    HistoryFilter? history,
    String? selectedPeriod,
    String? wallet,
    bool clearWallet = false,
  }) async {
    if (history != null) {
      filter = history;
      _setHistoryPage(1);
    }
    if (selectedPeriod != null && selectedPeriod != period) {
      period = selectedPeriod;
      _invalidate([_Section.summary, _Section.report], discard: true);
      state = state.copy(clearSummary: true, clearReport: true);
    }
    final selectedWallet = clearWallet ? null : wallet ?? reportWallet;
    if (selectedWallet != reportWallet) {
      reportWallet = selectedWallet;
      _invalidate([_Section.report], discard: true);
      state = state.copy(clearReport: true);
    }
    if (history != null) {
      await _load(_Section.history);
    } else if (state.tab == AppTab.home) {
      await _load(_Section.summary);
    } else {
      await _load(_Section.report);
    }
  }

  Future<void> renameProfile(String name) async {
    final epoch = _epoch;
    final result = await api.request(
      '/users/me',
      method: 'PATCH',
      data: {'name': name},
    );
    if (epoch != _epoch || state.profile == null) return;
    state = state.copy(
      profile: {...state.profile!, ...result['data'] as Json},
      error: state.error,
    );
  }

  Future<void> toggleHidden() async {
    final hidden = !state.hideBalance;
    state = state.copy(hideBalance: hidden, error: state.error);
    await api.vault.write('hidden_${api.accountId}', hidden.toString());
  }

  Future<bool> logout() async {
    final unresolved = await api.logout();
    _clearAccount();
    state = const AppData();
    return unresolved;
  }
}
