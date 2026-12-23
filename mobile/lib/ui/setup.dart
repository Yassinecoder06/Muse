import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/api.dart';
import '../data/background.dart';
import '../data/store.dart';
import 'theme.dart';

const defaultServer = 'https://muse.yassinejemmali.me';

class SignInPage extends StatefulWidget {
  const SignInPage(this.store, {super.key, required this.onDone});
  final Store store;
  final VoidCallback onDone;
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  late final _server = TextEditingController(text: widget.store.api?.server ?? defaultServer);
  final _pass = TextEditingController();
  bool _busy = false, _show = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final server = Api.cleanServer(_server.text);
    if (server == null) return setState(() => _error = 'That is not a web address.');
    if (_pass.text.isEmpty) return setState(() => _error = 'Type your Muse passphrase.');
    setState(() { _busy = true; _error = null; });
    try {
      await widget.store.signIn(server, _pass.text);
      widget.onDone();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.status == 401 ? 'That passphrase is not right.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AutofillGroup(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Muse', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: museViolet)),
                const SizedBox(height: 6),
                Text('Your notes, calendar and alarms.\nSign in with the passphrase you use on the web.', style: TextStyle(fontSize: 16, height: 1.4, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 28),
                TextField(controller: _server, keyboardType: TextInputType.url, autocorrect: false, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Address of your Muse')),
                const SizedBox(height: 14),
                TextField(
                  controller: _pass, obscureText: !_show, autocorrect: false, enableSuggestions: false, autofillHints: const [AutofillHints.password], onSubmitted: (_) => _go(),
                  decoration: InputDecoration(labelText: 'Passphrase', suffixIcon: IconButton(tooltip: _show ? 'Hide passphrase' : 'Show passphrase', icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show))),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)))),
                const SizedBox(height: 20),
                FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)), onPressed: _busy ? null : _go, child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Sign in', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the phone must allow before an alarm can be trusted.
class PhoneChecks extends StatefulWidget {
  const PhoneChecks(this.store, {super.key});
  final Store store;
  @override
  State<PhoneChecks> createState() => _PhoneChecksState();
}

class _PhoneChecksState extends State<PhoneChecks> with WidgetsBindingObserver {
  bool? _notify, _exact, _full, _battery;
  bool _xiaomi = false, _autostart = false, _lock = false, _testing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read(); // back from Android's settings
  }

  Future<void> _read() async {
    final notify = await Alarms.notificationsOn(), exact = await Alarms.exactOn(), full = await Phone.call<bool>('fullScreenOn'), battery = await Phone.call<bool>('batteryOn'), xiaomi = await Phone.call<bool>('xiaomi') ?? false;
    final autostart = await widget.store.db.get('autostart') != null, lock = await widget.store.db.get('lockscreen') != null;
    if (!mounted) return;
    final gained = _notify == false && notify;
    setState(() { _notify = notify; _exact = exact; _full = full; _battery = battery; _xiaomi = xiaomi; _autostart = autostart; _lock = lock; });
    if (gained) widget.store.sync();
  }

  Future<void> _askNotify() async {
    if (!await Alarms.askNotifications()) await Phone.call<bool>('openNotifications');
    await _read();
    await widget.store.sync();
  }

  Future<void> _opened(String key, String method) async {
    await Phone.call<bool>(method);
    await widget.store.db.set(key, 'opened');
    await _read();
  }

  Widget _check(String title, String why, bool? ok, VoidCallback fix, {bool unsure = false}) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(ok == true ? (unsure ? Icons.check_circle_outline : Icons.check_circle) : Icons.error_outline, color: ok == true ? const Color(0xFF2E9E6B) : scheme.error, semanticLabel: ok == true ? 'Allowed' : 'Needs you'),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(why, style: TextStyle(color: scheme.onSurfaceVariant)),
      trailing: ok == true && !unsure ? null : ok == true ? TextButton(onPressed: fix, child: const Text('Open')) : FilledButton.tonal(onPressed: fix, child: const Text('Allow')),
    );
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            _check('Notifications', 'So reminders can appear', _notify, _askNotify),
            if (_exact == false) _check('Exact alarms', 'So they ring at the right minute', _exact, Alarms.askExact),
            _check('Full screen', 'So an alarm shows over the lock screen', _full, () => Phone.call<bool>('openFullScreen')),
            _check('No battery limits', 'So the phone doesn’t put Muse to sleep', _battery, () => Phone.call<bool>('openBattery')),
            if (_xiaomi) ...[
              _check('Autostart', 'Xiaomi: turn it on for Muse, or alarms stop after a restart', _autostart, () => _opened('autostart', 'openAutostart'), unsure: true),
              _check('Show on lock screen', 'Xiaomi: in “Other permissions”, allow “Show on Lock screen” and “Open new windows while running in the background”', _lock, () => _opened('lockscreen', 'openXiaomiPermissions'), unsure: true),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: const Icon(Icons.alarm),
          label: Text(_testing ? 'Rings in 5 seconds. Lock your phone now.' : 'Ring a test alarm'),
          onPressed: _testing || _notify != true ? null : () async {
            setState(() => _testing = true);
            await Alarms(widget.store.db).test();
            await Future<void>.delayed(const Duration(seconds: 6));
            if (mounted) setState(() => _testing = false);
          },
        ),
      ]);
}

class PhoneSetupPage extends StatelessWidget {
  const PhoneSetupPage(this.store, {super.key, required this.onDone});
  final Store store;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Make alarms ring')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          Text('Android needs your permission for each of these. You can change them later in Settings.', style: TextStyle(fontSize: 15, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          PhoneChecks(store),
        ]),
        bottomNavigationBar: SafeArea(minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)), onPressed: onDone, child: const Text('Continue', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)))),
      );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.store, {super.key, required this.onSignIn});
  final Store store;
  final VoidCallback onSignIn;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _sound;
  bool? _push;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final uri = await widget.store.db.get('sound'), name = await Phone.call<String>('soundName', uri ?? 'content://settings/system/alarm_alert'), push = await widget.store.db.get('push') != null;
    if (mounted) setState(() { _sound = name ?? 'Phone’s alarm sound'; _push = push; });
  }

  Future<void> _pick() async {
    final uri = await Phone.call<String>('pickSound', await widget.store.db.get('sound'));
    if (uri == null) return;
    await widget.store.db.set('sound', uri);
    await widget.store.refresh(); // sets every alarm again with the new sound
    await _read();
  }

  Future<void> _connect() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await listenForPings(widget.store, background: false)) messenger.showSnackBar(const SnackBar(content: Text('Install the free ntfy app first, open it once, then try again.')));
    await Future<void>.delayed(const Duration(seconds: 2));
    await _read();
  }

  Future<void> _signOut() async {
    final waiting = widget.store.waiting;
    final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Sign out?'),
              content: Text(waiting > 0 ? '$waiting change${waiting == 1 ? ' has' : 's have'} not reached Muse yet and will be lost. Everything already in Muse stays there.' : 'Your notes and alarms are removed from this phone. Everything stays in Muse.'),
              actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out'))],
            ));
    if (sure != true) return;
    if (mounted) Navigator.pop(context);
    await widget.store.signOut();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final s = widget.store, last = s.lastSync;
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
              const SectionTitle('Alarms on this phone'),
              PhoneChecks(s),
              const SizedBox(height: 12),
              Card(clipBehavior: Clip.antiAlias, child: ListTile(leading: const Icon(Icons.music_note), title: const Text('Alarm sound'), subtitle: Text(_sound ?? ''), trailing: const Icon(Icons.chevron_right), onTap: _pick)),
              const SectionTitle('Muse'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  ListTile(
                    leading: Icon(s.state == SyncState.signedOut || s.state == SyncState.offline ? Icons.cloud_off : Icons.cloud_done_outlined),
                    title: Text(switch (s.state) { SyncState.offline => 'Muse can’t be reached', SyncState.signedOut => 'Signed out by Muse', SyncState.syncing => 'Updating…', _ => 'Up to date' }),
                    subtitle: Text([Uri.parse(s.api?.server ?? defaultServer).host, if (last != null) 'updated ${TimeOfDay.fromDateTime(last).format(context)}', if (s.waiting > 0) '${s.waiting} waiting to be sent'].join(' · ')),
                    trailing: s.state == SyncState.signedOut ? FilledButton.tonal(onPressed: () { Navigator.pop(context); widget.onSignIn(); }, child: const Text('Sign in')) : IconButton(tooltip: 'Update now', icon: const Icon(Icons.sync), onPressed: s.sync),
                  ),
                  ListTile(
                    leading: Icon(_push == true ? Icons.bolt : Icons.schedule),
                    title: Text(_push == true ? 'Instant updates are on' : 'Updates every 15 minutes'),
                    subtitle: Text(_push == true ? 'An alarm set by ChatGPT or Claude arrives in seconds, through the ntfy app.' : 'With the ntfy app installed, new alarms arrive in seconds instead.'),
                    trailing: _push == true ? null : FilledButton.tonal(onPressed: _connect, child: const Text('Turn on')),
                  ),
                ]),
              ),
              const SectionTitle('On the web'),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(leading: const Icon(Icons.open_in_new), title: const Text('Open Muse on the web'), subtitle: const Text('For research, the note graph, photo notes, chat, templates, and connecting ChatGPT, Claude or Gemini.'), onTap: () => Phone.call<bool>('openUrl', s.api?.server ?? defaultServer)),
              ),
              const SizedBox(height: 24),
              OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: Theme.of(context).colorScheme.error), onPressed: _signOut, child: const Text('Sign out')),
            ]),
          );
        },
      );
}
