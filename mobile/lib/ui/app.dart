import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../data/alarms.dart';
import '../data/background.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'alarms_page.dart';
import 'board/board_screen.dart';
import 'calendar.dart';
import 'entry_form.dart';
import 'entry_tile.dart';
import 'note_screen.dart';
import 'notes.dart';
import 'ring.dart';
import 'setup.dart';
import 'theme.dart';
import 'today.dart';

final _nav = GlobalKey<NavigatorState>();
final _showToday = ValueNotifier(0); // the morning summary was tapped
final _messenger = GlobalKey<ScaffoldMessengerState>();
final _noTheme = ValueNotifier<String?>(null); // until the store is open

class MuseApp extends StatefulWidget {
  const MuseApp({super.key, this.store});
  final Store? store; // given by tests
  @override
  State<MuseApp> createState() => _MuseAppState();
}

class _MuseAppState extends State<MuseApp> with WidgetsBindingObserver {
  Store? _store;
  bool _setup = false, _signIn = false;
  final _port = ReceivePort();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    if (widget.store != null) return setState(() => _store = widget.store);
    final store = await openStore(onTap: _tapped);
    // The background (an alarm button, a ping) changed something: read it again.
    IsolateNameServer.removePortNameMapping(refreshPort);
    IsolateNameServer.registerPortWithName(_port.sendPort, refreshPort);
    _port.listen((_) => store.refresh());
    const MethodChannel('muse/phone').setMethodCallHandler((call) async {
      if (call.method == 'shared') await _shared();
    });
    store.messages.addListener(() {
      final text = store.messages.value;
      if (text == null) return;
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 8)));
      store.messages.value = null;
    });
    // Android then opens the app's window in the same colours next time.
    store.theme.addListener(() => Phone.call<void>('theme', store.theme.value));
    final setup = store.signedIn && await store.db.get('setup') == null;
    setState(() { _store = store; _setup = setup; });
    final launch = await Alarms.plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) _tapped(launch!.notificationResponse!);
    await _shared();
    if (store.signedIn) await _connected(store);
  }

  Future<void> _connected(Store store) async {
    await store.db.set('name', await Phone.call<String>('name')); // the background cannot ask
    await store.sync();
    await startPeriodicSync();
    await Phone.call<void>('listen');
  }

  Future<void> _resumed() async {
    final store = _store;
    if (store == null) return;
    await store.refresh();
    await store.sync();
    if (store.signedIn) await Phone.call<void>('listen');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _resumed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    IsolateNameServer.removePortNameMapping(refreshPort);
    _port.close();
    super.dispose();
  }

  void _tapped(NotificationResponse response) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final alarm = alarmInfo(response.payload), store = _store, nav = _nav.currentState;
        if (alarm == null || store == null || nav == null) return;
        if (alarm.kind == 'summary') {
          nav.popUntil((route) => route.isFirst);
          _showToday.value++;
          return;
        }
        if (alarm.ring) {
          nav.push(MaterialPageRoute<void>(builder: (_) => RingScreen(store, alarm)));
        } else {
          final entry = store.entries.where((e) => e.id == alarm.id).firstOrNull;
          if (entry != null) openEntry(nav.context, store, entry.current(DateTime.now()) ?? entry);
        }
      });

  /// Text shared from another app becomes a note.
  Future<void> _shared() async {
    final store = _store;
    if (store == null || !store.signedIn) return; // kept until after sign-in
    final text = (await Phone.call<String>('takeShared'))?.trim();
    if (text == null || text.isEmpty) return;
    final lines = text.split('\n'), first = lines.first.trim(), short = lines.length > 1 && first.length <= 120;
    const escape = HtmlEscape(HtmlEscapeMode.element);
    final id = await store.createNote(title: short ? first : 'Shared note', content: (short ? lines.skip(1) : lines).map((l) => l.trim().isEmpty ? '<p><br></p>' : '<p>${escape.convert(l)}</p>').join());
    _nav.currentState?.push(MaterialPageRoute<void>(builder: (_) => NoteScreen(store, id)));
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    return ValueListenableBuilder(
      valueListenable: store?.theme ?? _noTheme,
      builder: (context, theme, _) => MaterialApp(
        title: 'Muse', navigatorKey: _nav, scaffoldMessengerKey: _messenger, debugShowCheckedModeBanner: false,
        theme: museLight, darkTheme: museDark, themeMode: switch (theme) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
        themeAnimationDuration: MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : themeFade, themeAnimationCurve: Curves.easeInOut,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en', 'GB')], // weeks start on Monday
        home: store == null
            ? const Scaffold()
            : ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  if (!store.signedIn || _signIn) {
                    return SignInPage(store, onDone: () async {
                      final setup = await store.db.get('setup') == null;
                      setState(() { _signIn = false; _setup = setup; });
                      await _connected(store);
                      await _shared();
                    });
                  }
                  if (_setup) return PhoneSetupPage(store, onDone: () { store.db.set('setup', 'done'); setState(() => _setup = false); });
                  return Home(store, onSignIn: () => setState(() => _signIn = true));
                }),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home(this.store, {super.key, required this.onSignIn});
  final Store store;
  final VoidCallback onSignIn;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  DateTime _day = dayOf(DateTime.now());

  void _goToday() => setState(() => _tab = 0);

  @override
  void initState() {
    super.initState();
    _showToday.addListener(_goToday);
  }

  @override
  void dispose() {
    _showToday.removeListener(_goToday);
    super.dispose();
  }

  Future<void> _add() async {
    final picked = await showModalBottomSheet<Object>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
          child: Lines([
            for (final t in const [EntryType.alarm, EntryType.task, EntryType.event, EntryType.note])
              ListTile(
                key: ValueKey('add-${t.name}'), contentPadding: const EdgeInsets.symmetric(vertical: 6),
                title: Text(t.word, style: const TextStyle(fontSize: 24, height: 1.2, letterSpacing: -.5, fontWeight: FontWeight.w700)),
                subtitle: Text(t.hint, style: const TextStyle(fontSize: 16)),
                onTap: () => Navigator.pop(context, t),
              ),
            ListTile(
              key: const ValueKey('add-board'), contentPadding: const EdgeInsets.symmetric(vertical: 6),
              title: const Text('Board', style: TextStyle(fontSize: 24, height: 1.2, letterSpacing: -.5, fontWeight: FontWeight.w700)),
              subtitle: const Text('Something to draw', style: TextStyle(fontSize: 16)),
              onTap: () => Navigator.pop(context, 'board'),
            ),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == 'board') {
      final id = await widget.store.createBoard();
      if (mounted) await openBoard(context, widget.store, id, fresh: true);
      return;
    }
    final type = picked as EntryType;
    if (type == EntryType.note) {
      final id = await widget.store.createNote();
      if (mounted) await openNote(context, widget.store, id, fresh: true);
      return;
    }
    // From the calendar, the new item goes on the chosen day.
    final day = _tab == 1 && !_day.isBefore(dayOf(DateTime.now())) ? _day : null;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EntryForm(widget.store, type: type, day: day)));
  }

  Widget _settings([Color? color]) => IconButton(tooltip: 'Settings', color: color ?? Theme.of(context).colorScheme.onSurfaceVariant, icon: const Icon(Icons.settings_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SettingsPage(widget.store, onSignIn: widget.onSignIn))));

  Widget _tabButton(int i, String name) {
    final scheme = Theme.of(context).colorScheme, here = _tab == i;
    return Expanded(
      child: Semantics(
        button: true, selected: here, label: name, hint: 'Tab ${i + 1} of 4', excludeSemantics: true, onTap: () => setState(() => _tab = i),
        child: InkResponse(
          key: ValueKey('tab-$name'), onTap: () => setState(() => _tab = i), radius: 44,
          child: SizedBox(height: 74, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(name, style: TextStyle(fontSize: 16, fontWeight: here ? FontWeight.w700 : FontWeight.w400, color: here ? scheme.primary : scheme.onSurfaceVariant))))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store, theme = Theme.of(context), scheme = theme.colorScheme;
    final notice = switch (s.state) {
      SyncState.signedOut => ('Muse signed this phone out. Tap to sign in again.', widget.onSignIn),
      SyncState.offline => ('Muse can’t be reached. ${s.waiting > 0 ? 'Your changes are kept and sent later.' : 'Alarms still ring.'}', () { s.sync(); }),
      _ => null,
    };
    Widget page(int i, Widget child) => TickerMode(enabled: _tab == i, child: i == 0 ? child : SafeArea(bottom: false, child: child));
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (done, _) {
        if (!done) setState(() => _tab = 0);
      },
      child: AnnotatedRegion(
        value: bars(theme.brightness, onSky: _tab == 0),
        child: Scaffold(
          body: RefreshIndicator(
              onRefresh: s.sync,
              child: IndexedStack(index: _tab, children: [
                page(0, TodayPage(s, settings: _settings)),
                page(1, CalendarPage(s, day: _day, onDay: (d) => setState(() => _day = d), settings: _settings())),
                page(2, NotesPage(s, settings: _settings())),
                page(3, AlarmsPage(s, settings: _settings())),
              ])),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            if (notice != null)
              Material(
                  color: scheme.secondaryContainer,
                  child: InkWell(onTap: notice.$2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12), child: Row(children: [Expanded(child: Text(notice.$1, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: scheme.onSecondaryContainer)))])))),
            Container(
              decoration: BoxDecoration(color: scheme.surface, border: Border(top: BorderSide(color: scheme.outlineVariant))),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SafeArea(
                top: false,
                child: Row(children: [
                  _tabButton(0, 'Today'), _tabButton(1, 'Calendar'),
                  Tooltip(
                    message: 'Add',
                    child: Semantics(
                      button: true, label: 'Add', excludeSemantics: true, onTap: _add,
                      child: Material(color: scheme.primary, shape: leafShape(27, tight: 9), clipBehavior: Clip.antiAlias, child: InkWell(key: const ValueKey('add'), onTap: _add, child: SizedBox.square(dimension: 54, child: Icon(Icons.add_rounded, size: 34, color: scheme.onPrimary)))),
                    ),
                  ),
                  _tabButton(2, 'Notes'), _tabButton(3, 'Alarms'),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
