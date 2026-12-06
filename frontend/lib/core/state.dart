import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api.dart';
import 'calendar_store.dart';
import 'calendar_sync.dart';
import 'models.dart';

const configuredUrl = String.fromEnvironment('API_BASE_URL');
final apiProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    baseUrl: configuredUrl.isEmpty ? ApiClient.defaultUrl() : configuredUrl,
  ),
);
final calendarStoreProvider = Provider<CalendarStore>((ref) {
  final store = CalendarStore();
  ref.onDispose(() => unawaited(store.close()));
  return store;
});
final appProvider = NotifierProvider<AppController, AppData>(AppController.new);

enum AppTab { home, wallets, history, reports }

final currentTimeProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

enum _Section {
  wallets,
  categories,
  summary,
  recent,
  history,
  report,
  calendarMonth,
  calendarDay,
  payday,
}

class FetchStatus {
  final bool loading;
  final DateTime? syncedAt;
  final String? error;
  const FetchStatus({this.loading = false, this.syncedAt, this.error});
}

class AppData {
  final bool booting, loading, hideBalance, online;
  final AppTab tab;
  final bool ready, walletsFresh, cursorHistory, hasMoreHistory;
  final Json? profile, summary, report, calendarMonth, calendarEntries, payday;
  final FetchStatus reportStatus,
      calendarMonthStatus,
      calendarDayStatus,
      calendarSyncStatus,
      paydayStatus;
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
    this.calendarMonth,
    this.calendarEntries,
    this.payday,
    this.reportStatus = const FetchStatus(),
    this.calendarMonthStatus = const FetchStatus(),
    this.calendarDayStatus = const FetchStatus(),
    this.calendarSyncStatus = const FetchStatus(),
    this.paydayStatus = const FetchStatus(),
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
    Json? calendarMonth,
    Json? calendarEntries,
    Json? payday,
    FetchStatus? reportStatus,
    FetchStatus? calendarMonthStatus,
    FetchStatus? calendarDayStatus,
    FetchStatus? calendarSyncStatus,
    FetchStatus? paydayStatus,
    bool clearCalendarMonth = false,
    bool clearCalendarEntries = false,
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
    calendarMonth: clearCalendarMonth
        ? null
        : calendarMonth ?? this.calendarMonth,
    calendarEntries: clearCalendarEntries
        ? null
        : calendarEntries ?? this.calendarEntries,
    payday: payday ?? this.payday,
    reportStatus: reportStatus ?? this.reportStatus,
    calendarMonthStatus: calendarMonthStatus ?? this.calendarMonthStatus,
    calendarDayStatus: calendarDayStatus ?? this.calendarDayStatus,
    calendarSyncStatus: calendarSyncStatus ?? this.calendarSyncStatus,
    paydayStatus: paydayStatus ?? this.paydayStatus,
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
  final _loads = <(_Section, int, String), Future<void>>{};
  final _historyCursors = <String>[];
  String? _nextCursor;
  static const _catalogLifetime = Duration(minutes: 1);
  String period = 'current_month';
  String? reportWallet;
  bool showCalendar = false;
  DateTime? _calendarDate, _periodStart, _paydayDay;
  final _calendarCursors = <String>[];
  Future<void>? _calendarSync;
  DateTime? _calendarLastAttempt;
  bool _calendarSyncAgain = false;
  static const _calendarSyncInterval = Duration(minutes: 1);
  int get calendarPage => _calendarCursors.length + 1;
  DateTime get calendarDate => _calendarDate ?? wibDay(_now());
  DateTime _now() => ref.read(currentTimeProvider)();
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
    showCalendar = false;
    _calendarDate = _periodStart = _paydayDay = null;
    _calendarCursors.clear();
    _calendarSync = null;
    _calendarLastAttempt = null;
    _calendarSyncAgain = false;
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
    AppTab.reports => showCalendar ? _Section.calendarMonth : _Section.report,
  };

  List<_Section> get _activeSections => switch (state.tab) {
    AppTab.home => [
      _Section.wallets,
      _Section.summary,
      _Section.recent,
      _Section.payday,
    ],
    AppTab.wallets => [_Section.wallets],
    AppTab.history => [_Section.history, _Section.wallets, _Section.categories],
    AppTab.reports => [
      if (showCalendar) ...[
        _Section.calendarMonth,
        _Section.calendarDay,
      ] else
        _Section.report,
      _Section.wallets,
    ],
  };

  void _updateStatus() {
    final active = _activeSections;
    final error = active
        .where(
          (section) => switch (section) {
            _Section.report ||
            _Section.calendarMonth ||
            _Section.calendarDay ||
            _Section.payday => false,
            _ => true,
          },
        )
        .map((section) => _errors[section])
        .nonNulls
        .firstOrNull;
    bool loading(_Section section) => _loads.keys.any(
      (key) => key.$1 == section && key.$2 == (_versions[section] ?? 0),
    );
    FetchStatus status(_Section section) => FetchStatus(
      loading: loading(section),
      syncedAt: _snapshots[section],
      error: _errors[section],
    );
    final primary = _primary;
    state = state.copy(
      loading: active.any(loading),
      reportStatus: status(_Section.report),
      calendarMonthStatus: status(_Section.calendarMonth),
      calendarDayStatus: status(_Section.calendarDay),
      paydayStatus: status(_Section.payday),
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
    unawaited(_syncCalendar(force: force));
    if (force && state.tab == AppTab.history && filter.page != 1) {
      _setHistoryPage(1);
    }
    if (force &&
        state.tab == AppTab.reports &&
        showCalendar &&
        calendarPage > 1) {
      _resetCalendarEntries();
    }
    return _refreshActive(reloadCatalog: force);
  }

  Future<void> _refreshActive({bool reloadCatalog = false}) async {
    if (state.profile == null) return;
    _checkWibRollover();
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
    return time == null || _now().difference(time) >= _catalogLifetime;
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
          _now().difference(walletTime) >= const Duration(seconds: 15))
        _load(_Section.wallets),
      if (force) _load(_Section.categories) else loadCategories(),
    ]);
  }

  Future<void> _load(_Section section) async {
    if (state.profile == null) return;
    final epoch = _epoch;
    final version = _versions[section] ?? 0;
    final cursor = switch (section) {
      _Section.calendarDay => _calendarCursors.lastOrNull,
      _Section.history => _historyCursors.lastOrNull,
      _ => null,
    };
    final query = switch (section) {
      _Section.wallets ||
      _Section.categories => <String, dynamic>{'include_archived': true},
      _Section.summary => <String, dynamic>{'period': period},
      _Section.report => <String, dynamic>{
        'period': period,
        if (reportWallet != null) 'wallet_id': reportWallet,
      },
      _Section.calendarMonth => <String, dynamic>{
        'month': isoDay(calendarDate).substring(0, 7),
        if (reportWallet != null) 'wallet_id': reportWallet,
      },
      _Section.calendarDay => <String, dynamic>{
        'date': isoDay(calendarDate),
        if (reportWallet != null) 'wallet_id': reportWallet,
        if (cursor != null) 'cursor': cursor,
      },
      _Section.payday => <String, dynamic>{},
      _Section.recent => <String, dynamic>{'limit': 5},
      _Section.history => filter.query,
    };
    final loadKey = (section, version, '$query|$cursor');
    final running = _loads[loadKey];
    if (running != null) return running;

    bool current() => epoch == _epoch && version == (_versions[section] ?? 0);
    final task = _loadSection(section, query, cursor, current);
    _loads[loadKey] = task;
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
      if (section == _Section.calendarMonth ||
          section == _Section.calendarDay) {
        await _loadLocalCalendar(section, query, current);
        return;
      }
      final path = switch (section) {
        _Section.wallets => '/wallets',
        _Section.categories => '/categories',
        _Section.summary => '/dashboard/summary',
        _Section.report => '/reports/category-breakdown',
        _Section.calendarMonth || _Section.calendarDay => throw StateError(
          'Calendar reports use the local database.',
        ),
        _Section.payday => '/payday',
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
        _Section.calendarMonth || _Section.calendarDay => state,
        _Section.payday => state.copy(payday: result),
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
      _snapshots[section] = _now();
    } on ApiFailure catch (e) {
      if (!current()) return;
      if (section == _Section.payday &&
          e.status == 404 &&
          state.payday == null) {
        state = state.copy(payday: {'status': 'unavailable'});
      } else {
        _errors[section] = e.toString();
      }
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
        _Section.calendarDay,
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
    unawaited(_syncCalendar(force: true));
    if (calendarPage > 1) _resetCalendarEntries();
    await _refreshActive();
  }

  Future<void> _loadLocalCalendar(
    _Section section,
    Json query,
    bool Function() current,
  ) async {
    final store = ref.read(calendarStoreProvider);
    final accountId = state.profile!['id'] as String;
    final wallet = query['wallet_id'] as String?;
    final monthly = section == _Section.calendarMonth;
    final snapshot = monthly
        ? await store.month(
            accountId,
            DateTime.parse("${query['month']}-01"),
            walletId: wallet,
          )
        : await store.day(
            accountId,
            DateTime.parse(query['date'] as String),
            walletId: wallet,
            cursor: query['cursor'] as String?,
          );
    if (!current()) return;
    _errors.remove(section);
    if (snapshot == null) return;
    _snapshots[section] = snapshot.syncedAt;
    final previous = state.calendarSyncStatus;
    state = state.copy(
      calendarMonth: monthly ? snapshot.data : null,
      calendarEntries: monthly ? null : snapshot.data,
      calendarSyncStatus: FetchStatus(
        loading: previous.loading,
        error: previous.error,
        syncedAt: snapshot.syncedAt,
      ),
      error: state.error,
    );
  }

  Future<void> _syncCalendar({required bool force}) {
    final accountId = state.profile?['id'] as String?;
    if (accountId == null) return Future.value();
    if (_calendarSync case final running?) {
      if (force) _calendarSyncAgain = true;
      return running;
    }
    final now = _now();
    if (!force &&
        _calendarLastAttempt != null &&
        now.difference(_calendarLastAttempt!) < _calendarSyncInterval) {
      return Future.value();
    }

    final epoch = _epoch;
    _calendarLastAttempt = now;
    return _calendarSync = Future<void>.microtask(() async {
      bool current() => epoch == _epoch;
      if (!current()) return;
      state = state.copy(
        calendarSyncStatus: FetchStatus(
          loading: true,
          syncedAt: state.calendarSyncStatus.syncedAt,
        ),
        error: state.error,
      );
      try {
        final store = ref.read(calendarStoreProvider);
        final entries = await fetchPostedHistory(api, current);
        if (!current()) return;
        final syncedAt = _now();
        await store.replace(accountId, entries, syncedAt);
        if (!current()) return;
        state = state.copy(
          calendarSyncStatus: FetchStatus(syncedAt: syncedAt),
          error: state.error,
        );
        if (state.tab == AppTab.reports && showCalendar) {
          _invalidate([_Section.calendarMonth, _Section.calendarDay]);
          unawaited(reloadCalendar());
        }
      } catch (_) {
        if (current()) {
          state = state.copy(
            calendarSyncStatus: FetchStatus(
              syncedAt: state.calendarSyncStatus.syncedAt,
              error:
                  'Sinkronisasi riwayat gagal. Tarik halaman Riwayat ke bawah untuk mencoba lagi.',
            ),
            error: state.error,
          );
        }
      } finally {
        if (current()) {
          _calendarSync = null;
          if (_calendarSyncAgain) {
            _calendarSyncAgain = false;
            unawaited(_syncCalendar(force: true));
          }
        }
      }
    });
  }

  Future<void> reloadCalendar() =>
      Future.wait([_load(_Section.calendarMonth), _load(_Section.calendarDay)]);

  void _checkWibRollover() {
    final day = wibDay(_now());
    final start = switch (period) {
      'today' => day,
      'week' => day.subtract(Duration(days: day.weekday - 1)),
      'current_month' => DateTime.utc(day.year, day.month),
      _ => null,
    };
    if (start != _periodStart) {
      _periodStart = start;
      _invalidate([_Section.summary, _Section.report], discard: true);
      state = state.copy(clearSummary: true, clearReport: true);
    }
    if (day != _paydayDay) {
      _paydayDay = day;
      _invalidate([_Section.payday]);
    }
  }

  Future<void> setReportView({required bool calendar}) async {
    if (showCalendar == calendar) return;
    showCalendar = calendar;
    if (calendar) _calendarDate ??= wibDay(_now());
    _updateStatus();
    if (calendar) {
      await reloadCalendar();
    } else {
      await _refreshActive();
    }
  }

  Future<void> selectCalendarDay(DateTime day) async {
    final previous = calendarDate;
    if (day == previous) return;
    _calendarDate = day;
    final monthChanged =
        day.year != previous.year || day.month != previous.month;
    if (monthChanged) _invalidate([_Section.calendarMonth], discard: true);
    _resetCalendarEntries(clearMonth: monthChanged);
    if (state.tab != AppTab.reports || !showCalendar) return;
    await Future.wait([
      if (monthChanged) _load(_Section.calendarMonth),
      _load(_Section.calendarDay),
    ]);
  }

  Future<void> moveCalendarMonth(int delta) {
    final current = calendarDate;
    final lastDay = DateTime.utc(current.year, current.month + delta + 1, 0);
    final day = current.day <= lastDay.day ? current.day : lastDay.day;
    return selectCalendarDay(DateTime.utc(lastDay.year, lastDay.month, day));
  }

  Future<void> moveCalendarPage({required bool next}) async {
    if (next) {
      final cursor = state.calendarEntries?['next_cursor'] as String?;
      if (cursor == null) return;
      _calendarCursors.add(cursor);
    } else {
      if (_calendarCursors.isEmpty) return;
      _calendarCursors.removeLast();
    }
    _invalidate([_Section.calendarDay], discard: true);
    state = state.copy(
      clearCalendarEntries: true,
      calendarDayStatus: const FetchStatus(),
    );
    await _load(_Section.calendarDay);
  }

  void _resetCalendarEntries({bool clearMonth = false}) {
    _calendarCursors.clear();
    _invalidate([_Section.calendarDay], discard: true);
    state = state.copy(
      clearCalendarEntries: true,
      clearCalendarMonth: clearMonth,
      calendarDayStatus: const FetchStatus(),
      calendarMonthStatus: clearMonth ? const FetchStatus() : null,
    );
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
      _periodStart = null;
      _invalidate([_Section.summary, _Section.report], discard: true);
      state = state.copy(
        clearSummary: true,
        clearReport: true,
        reportStatus: const FetchStatus(),
      );
    }
    final selectedWallet = clearWallet ? null : wallet ?? reportWallet;
    if (selectedWallet != reportWallet) {
      reportWallet = selectedWallet;
      _invalidate([_Section.report, _Section.calendarMonth], discard: true);
      state = state.copy(clearReport: true, reportStatus: const FetchStatus());
      _resetCalendarEntries(clearMonth: true);
    }
    _checkWibRollover();
    _updateStatus();
    if (history != null) {
      await _load(_Section.history);
    } else if (state.tab == AppTab.home) {
      await _load(_Section.summary);
    } else if (state.tab == AppTab.reports) {
      if (showCalendar) {
        await reloadCalendar();
      } else {
        await _refreshActive();
      }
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
