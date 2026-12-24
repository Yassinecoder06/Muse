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
    final type = await showModalBottomSheet<EntryType>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final t in const [EntryType.alarm, EntryType.task, EntryType.event, EntryType.note])
              ListTile(
                key: ValueKey('add-${t.name}'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                leading: Container(width: 48, height: 48, decoration: BoxDecoration(color: t.color(context).withValues(alpha: .14), borderRadius: BorderRadius.circular(14)), child: Icon(t.icon, color: t.color(context))),
                title: Text(t.word, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                subtitle: Text(t.hint),
                onTap: () => Navigator.pop(context, t),
              ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
    if (type == null || !mounted) return;
    if (type == EntryType.note) {
      final id = await widget.store.createNote();
      if (mounted) await openNote(context, widget.store, id, fresh: true);
      return;
    }
    // From the calendar, the new item goes on the chosen day.
    final day = _tab == 1 && !_day.isBefore(dayOf(DateTime.now())) ? _day : null;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EntryForm(widget.store, type: type, day: day)));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store, scheme = Theme.of(context).colorScheme;
    const names = ['Today', 'Calendar', 'Notes', 'Alarms'];
    final notice = switch (s.state) {
      SyncState.signedOut => ('Muse signed this phone out. Tap to sign in again.', widget.onSignIn),
      SyncState.offline => ('Muse can’t be reached. ${s.waiting > 0 ? 'Your changes are kept and sent later.' : 'Alarms still ring.'}', () { s.sync(); }),
      _ => null,
    };
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (done, _) {
        if (!done) setState(() => _tab = 0);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(names[_tab]), actions: [
          IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SettingsPage(s, onSignIn: widget.onSignIn)))),
          const SizedBox(width: 4),
        ]),
        body: Column(children: [
          if (notice != null)
            Material(
                color: scheme.secondaryContainer,
                child: InkWell(onTap: notice.$2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(children: [Icon(Icons.cloud_off, size: 18, color: scheme.onSecondaryContainer), const SizedBox(width: 10), Expanded(child: Text(notice.$1, style: TextStyle(color: scheme.onSecondaryContainer)))])))),
          Expanded(
              child: RefreshIndicator(
                  onRefresh: s.sync,
                  child: IndexedStack(index: _tab, children: [TodayPage(s), CalendarPage(s, day: _day, onDay: (d) => setState(() => _day = d)), NotesPage(s), AlarmsPage(s)]))),
        ]),
        floatingActionButton: FloatingActionButton(tooltip: 'Add', onPressed: _add, backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, child: const Icon(Icons.add, size: 30)),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab, onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Today'),
            NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Calendar'),
            NavigationDestination(icon: Icon(Icons.sticky_note_2_outlined), selectedIcon: Icon(Icons.sticky_note_2), label: 'Notes'),
            NavigationDestination(icon: Icon(Icons.alarm_outlined), selectedIcon: Icon(Icons.alarm_on), label: 'Alarms'),
          ],
        ),
      ),
    );
  }
}
