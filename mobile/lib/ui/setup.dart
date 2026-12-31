import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/summary.dart';
import 'bird.dart';
import 'theme.dart';

class SignInPage extends StatefulWidget {
  const SignInPage(this.store, {super.key, required this.onDone});
  final Store store;
  final VoidCallback onDone;
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  late final _server = TextEditingController(text: widget.store.api?.server);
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
    final scheme = Theme.of(context).colorScheme, sky = Sky.of(context), inset = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion(
      value: bars(scheme.brightness, onSky: true),
      child: Scaffold(
        body: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              color: sky.color, padding: EdgeInsets.fromLTRB(22, inset + 20, 0, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Align(alignment: Alignment.centerRight, child: Bird(BirdPose.perch, width: 250, roam: 90)),
                const Text('Muse', style: TextStyle(fontSize: 46, height: 1, letterSpacing: -2, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 6),
                Padding(padding: const EdgeInsets.only(right: 22), child: Text('Your notes, calendar and alarms.', style: TextStyle(fontSize: 18, height: 1.3, color: sky.dim))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 32),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(controller: _server, keyboardType: TextInputType.url, autocorrect: false, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Address of your Muse', hintText: 'https://muse.example.com')),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _pass, obscureText: !_show, autocorrect: false, enableSuggestions: false, autofillHints: const [AutofillHints.password], onSubmitted: (_) => _go(),
                    decoration: InputDecoration(labelText: 'Passphrase', suffixIcon: IconButton(tooltip: _show ? 'Hide passphrase' : 'Show passphrase', icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show))),
                  ),
                  const SizedBox(height: 10),
                  Text('The passphrase you use on the web.', style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant)),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)))),
                  const SizedBox(height: 18),
                  FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)), onPressed: _busy ? null : _go, child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Sign in')),
                ]),
              ),
            ),
          ]),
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
  bool? _notify, _exact, _full, _battery, _instant;
  bool _xiaomi = false, _autostart = false, _lock = false, _testing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_read); // the connection opens a little later, and then syncs
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_read);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read(); // back from Android's settings
  }

  Future<void> _read() async {
    final notify = await Alarms.notificationsOn(), exact = await Alarms.exactOn(), full = await Phone.call<bool>('fullScreenOn'), battery = await Phone.call<bool>('batteryOn'), xiaomi = await Phone.call<bool>('xiaomi') ?? false;
    final autostart = await widget.store.db.get('autostart') != null, lock = await widget.store.db.get('lockscreen') != null;
    final instant = await Phone.call<bool>('connected');
    if (!mounted) return;
    final gained = _notify == false && notify;
    setState(() { _notify = notify; _exact = exact; _full = full; _battery = battery; _xiaomi = xiaomi; _autostart = autostart; _lock = lock; _instant = instant; });
    if (gained) widget.store.sync();
  }

  Future<void> _askNotify() async {
    if (!await Alarms.askNotifications()) await Phone.call<bool>('openNotifications');
    await _read();
    await widget.store.sync();
  }

  Future<void> _connect() async {
    await Phone.call<void>('listen');
    await Future<void>.delayed(const Duration(seconds: 3));
    await _read();
  }

  Future<void> _opened(String key, String method) async {
    await Phone.call<bool>(method);
    await widget.store.db.set(key, 'opened');
    await _read();
  }

  Widget _check(String title, String why, bool? ok, VoidCallback fix, {bool unsure = false, String action = 'Allow'}) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(ok == true ? (unsure ? Icons.check_circle_outline : Icons.check_circle) : Icons.error_outline, color: ok == true ? scheme.primary : scheme.error, semanticLabel: ok == true ? 'Allowed' : 'Needs you'),
      title: Text(title),
      subtitle: Text(why),
      trailing: ok == true && !unsure ? null : ok == true ? TextButton(onPressed: fix, child: const Text('Open')) : FilledButton.tonal(onPressed: fix, child: Text(action)),
    );
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Lines([
            _check('Notifications', 'So reminders can appear', _notify, _askNotify),
            if (_exact == false) _check('Exact alarms', 'So they ring at the right minute', _exact, Alarms.askExact),
            _check('Full screen', 'So an alarm shows over the lock screen', _full, () => Phone.call<bool>('openFullScreen')),
            _check('No battery limits', 'So the phone doesn’t put Muse to sleep', _battery, () => Phone.call<bool>('openBattery')),
            _check('Instant updates', _instant == true ? 'Connected to Muse: an alarm set by ChatGPT or Claude arrives in seconds' : 'Not connected to Muse right now. New alarms can take 15 minutes to arrive', _instant, _connect, action: 'Connect'),
            if (_xiaomi) ...[
              _check('Autostart', 'Xiaomi: turn it on for Muse, or alarms stop after a restart', _autostart, () => _opened('autostart', 'openAutostart'), unsure: true),
              _check('Show on lock screen', 'Xiaomi: in “Other permissions”, allow “Show on Lock screen” and “Open new windows while running in the background”', _lock, () => _opened('lockscreen', 'openXiaomiPermissions'), unsure: true),
            ],
        ]),
        const SizedBox(height: 18),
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
        body: ListView(padding: const EdgeInsets.fromLTRB(22, 4, 22, 24), children: [
          Text('Android needs your permission for each of these. You can change them later in Settings.', style: TextStyle(fontSize: 15, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          PhoneChecks(store),
        ]),
        bottomNavigationBar: SafeArea(minimum: const EdgeInsets.fromLTRB(22, 8, 22, 12), child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)), onPressed: onDone, child: const Text('Continue'))),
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
  String? _sound, _summary;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final uri = await widget.store.db.get('sound'), name = await Phone.call<String>('soundName', uri ?? 'content://settings/system/alarm_alert');
    final summary = await widget.store.db.get('summary') ?? summaryDefault;
    if (mounted) setState(() { _sound = name ?? 'Phone’s alarm sound'; _summary = summary; });
  }

  Future<void> _pick() async {
    final uri = await Phone.call<String>('pickSound', await widget.store.db.get('sound'));
    if (uri == null) return;
    await widget.store.db.set('sound', uri);
    await widget.store.refresh(); // sets every alarm again with the new sound
    await _read();
  }

  Future<void> _setSummary(String value) async {
    await widget.store.db.set('summary', value);
    await _read();
    await widget.store.refresh(); // sets the coming mornings again
  }

  Future<void> _pickSummary() async {
    final (hour, minute) = parseClock(_summary) ?? (8, 0);
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: hour, minute: minute), builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
    if (t != null) await _setSummary(clockKey(DateTime(0, 1, 1, t.hour, t.minute)));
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
    await Phone.call<void>('stopListening');
    await widget.store.signOut();
    await Phone.call<bool>('forgetPictures', {'shared': true});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final s = widget.store, last = s.lastSync;
          return Scaffold(
            appBar: AppBar(title: const Text('Settings')),
            body: ListView(padding: const EdgeInsets.fromLTRB(22, 0, 22, 32), children: [
              const SectionTitle('Alarms on this phone'),
              PhoneChecks(s),
              const SizedBox(height: 12),
              Lines([ListTile(title: const Text('Alarm sound'), subtitle: Text(_sound ?? ''), trailing: const Icon(Icons.chevron_right), onTap: _pick)]),
              const SectionTitle('Appearance'),
              ValueListenableBuilder(
                valueListenable: s.theme,
                builder: (context, theme, _) => SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [ButtonSegment(value: '', label: Text('Automatic')), ButtonSegment(value: 'light', label: Text('Light')), ButtonSegment(value: 'dark', label: Text('Dark'))],
                  selected: {theme ?? ''}, onSelectionChanged: (choice) => s.setTheme(choice.single.isEmpty ? null : choice.single),
                ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text('Automatic follows your phone.', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant))),
              const SectionTitle('Morning summary'),
              Lines([
                  SwitchListTile(
                    title: const Text('Show the day ahead'), subtitle: const Text('One notification each morning. Quiet on days with nothing planned.'),
                    value: _summary != 'off', onChanged: (on) => _setSummary(on ? summaryDefault : 'off'),
                  ),
                  if (_summary != null && _summary != 'off') ListTile(title: const Text('Time'), trailing: Text(_summary!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)), onTap: _pickSummary),
              ]),
              const SectionTitle('Muse'),
              Lines([
                  ListTile(
                    leading: Icon(s.state == SyncState.signedOut || s.state == SyncState.offline ? Icons.cloud_off : Icons.cloud_done_outlined),
                    title: Text(switch (s.state) { SyncState.offline => 'Muse can’t be reached', SyncState.signedOut => 'Signed out by Muse', SyncState.syncing => 'Updating…', _ => 'Up to date' }),
                    subtitle: Text([Uri.parse(s.api?.server ?? '').host, if (last != null) 'updated ${TimeOfDay.fromDateTime(last).format(context)}', if (s.waiting > 0) '${s.waiting} waiting to be sent'].join(' · ')),
                    trailing: s.state == SyncState.signedOut ? FilledButton.tonal(onPressed: () { Navigator.pop(context); widget.onSignIn(); }, child: const Text('Sign in')) : IconButton(tooltip: 'Update now', icon: const Icon(Icons.sync), onPressed: s.sync),
                  ),
              ]),
              const SectionTitle('On the web'),
              Lines([ListTile(trailing: const Icon(Icons.open_in_new), title: const Text('Open Muse on the web'), subtitle: const Text('For research, the note graph, photo notes, chat, templates, and connecting ChatGPT, Claude or Gemini.'), onTap: () => Phone.call<bool>('openUrl', s.api?.server ?? ''))]),
              const SizedBox(height: 24),
              OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: Theme.of(context).colorScheme.onSurface, side: BorderSide(color: Theme.of(context).colorScheme.outline, width: 2)), onPressed: _signOut, child: const Text('Sign out')),
            ]),
          );
        },
      );
}
