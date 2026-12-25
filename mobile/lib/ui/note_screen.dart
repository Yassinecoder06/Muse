import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:webview_flutter/webview_flutter.dart';
import '../data/alarms.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'bird.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// Notes written by ChatGPT or Claude can be Markdown; shown and saved as HTML,
/// by the same rules as the web editor.
({String html, String? title}) prepareContent(String raw) {
  var source = raw;
  String? title;
  final h1 = RegExp(r'^\s*#\s+([^\n]+)\n?').firstMatch(source);
  if (h1 != null) {
    title = h1[1]!.replaceAll(RegExp(r'[*_`]'), '').trim();
    source = source.substring(h1.end).trim();
  }
  final marked = RegExp(r'(?:^#{1,6}\s+|^\s*[-*+]\s+|^\s*\d+\.\s+|^\s*>\s+|```|\*\*[^*]+\*\*|__[^_]+__|~~[^~]+~~|^\s*---+\s*$)', multiLine: true).hasMatch(source);
  final html = RegExp(r'<(?:p|div|h[1-6]|ul|ol|table|blockquote|section)\b', caseSensitive: false).hasMatch(source);
  if (!marked && html) return (html: source, title: title);
  return (html: md.markdownToHtml(source, extensionSet: md.ExtensionSet.gitHubFlavored).replaceAll(RegExp(r'>\s*\n\s*<'), '><').trim(), title: title);
}

class NoteScreen extends StatefulWidget {
  const NoteScreen(this.store, this.id, {super.key, this.fresh = false});
  final Store store;
  final String id;
  final bool fresh;
  @override
  State<NoteScreen> createState() => _NoteScreenState();
}

class _NoteScreenState extends State<NoteScreen> with WidgetsBindingObserver {
  late final WebViewController _web;
  bool _ready = false, _leaving = false;
  String? _base; // the content this editor started from: how Muse sees a clash
  String? _title;

  Note? get _note => widget.store.notes.where((n) => n.id == widget.id).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_changed);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) => r.url.startsWith('about:') || r.url.startsWith('data:') ? NavigationDecision.navigate : NavigationDecision.prevent))
      ..addJavaScriptChannel('Muse', onMessageReceived: (m) => _heard(jsonDecode(m.message) as Map<String, dynamic>));
    Future.wait([rootBundle.loadString('assets/editor.html'), for (final w in [400, 700]) rootBundle.load('assets/fonts/MuseGrotesk-$w.ttf').then((f) => base64Encode(f.buffer.asUint8List(f.offsetInBytes, f.lengthInBytes)))]).then((files) {
      if (!mounted) return;
      var page = files[0].replaceAll('__REGULAR__', files[1]).replaceAll('__BOLD__', files[2]);
      if (Theme.of(context).brightness == Brightness.dark) page = page.replaceFirst('<html>', '<html class="dark">'); // never opens white
      _web.loadHtmlString(page.replaceAll('__NONCE__', base64Url.encode(List.generate(18, (_) => Random.secure().nextInt(256)))));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) _flush();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) _dark();
  }

  void _dark() => _web.runJavaScript('dark(${Theme.of(context).brightness == Brightness.dark})');

  Future<void> _heard(Map<String, dynamic> m) async {
    switch (m['type']) {
      case 'ready':
        _ready = true;
        _dark();
        await _show(fresh: widget.fresh);
      case 'edit':
        await _save(m['value'] as String);
      case 'image':
        final src = m['value'] as String, got = await widget.store.api?.image(src);
        if (mounted) await _web.runJavaScript('image(${jsonEncode(src)}, ${got == null ? 'null' : jsonEncode('data:${got.$1};base64,${base64Encode(got.$2)}')})');
      case 'link':
        await Phone.call<bool>('openUrl', m['value']);
    }
  }

  static String _edited(DateTime at) {
    final day = dayName(at);
    return 'Edited ${const ['Today', 'Yesterday'].contains(day) ? day.toLowerCase() : 'on $day'} at ${clock.format(at)}';
  }

  Future<void> _show({bool fresh = false}) async {
    final note = _note;
    if (note == null) return;
    final ready = prepareContent(note.content);
    final untitled = note.title.isEmpty || note.title.toLowerCase() == 'untitled note' || note.title == 'untitled';
    final shown = await _web.runJavaScriptReturningResult('load(${jsonEncode({'title': untitled ? ready.title ?? '' : note.title, 'html': ready.html, 'editable': !note.readOnly, 'fresh': fresh, 'edited': _edited(note.updated)})})');
    if (shown == true || shown == 'true') {
      _base = note.content;
      _title = note.title;
    }
  }

  /// Muse sent a newer version while the note is open.
  void _changed() {
    if (!mounted) return;
    setState(() {});
    final note = _note;
    if (_ready && !_leaving && note != null && (note.content != _base || note.title != _title)) _show();
  }

  Future<void> _save(String json) async {
    final fields = jsonDecode(json) as Map<String, dynamic>;
    if (fields.isEmpty) return;
    final base = _base;
    if (fields.containsKey('content')) _base = fields['content'] as String;
    if (fields.containsKey('title')) _title = fields['title'] as String;
    await widget.store.saveNote(widget.id, fields, base: base);
  }

  Future<void> _flush() async {
    if (!_ready) return;
    final result = await _web.runJavaScriptReturningResult('take()');
    // Android hands back a JSON string of our JSON string.
    var text = result.toString();
    if (text.startsWith('"')) text = jsonDecode(text) as String;
    await _save(text);
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    await _flush();
    final note = _note;
    // Opened by mistake: leave no empty note behind.
    if (widget.fresh && note != null && note.title.isEmpty && note.plain.isEmpty && !note.content.contains('<img')) await widget.store.trashNote(note);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _trash() async {
    final note = _note;
    if (note == null) return;
    final messenger = ScaffoldMessenger.of(context), store = widget.store;
    await _flush();
    _leaving = true;
    await store.trashNote(_note ?? note);
    if (mounted) Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: const Text('Note moved to trash'), persist: false, action: SnackBarAction(label: 'Undo', onPressed: () => store.restoreNote(note))));
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: 96, leading: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 10), child: Tooltip(message: 'Back to notes', child: TextButton(onPressed: _leave, child: const Text('Notes', maxLines: 1))))),
          actions: [
            if (note != null) ...[
              if (note.readOnly) Flexible(child: Text('Edit this one on the web', style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.onSurfaceVariant))),
              IconButton(tooltip: note.favorite ? 'Remove from favourites' : 'Add to favourites', color: Theme.of(context).colorScheme.primary, icon: Icon(note.favorite ? Icons.star_rounded : Icons.star_border_rounded), onPressed: () => widget.store.saveNote(note.id, {'favorite': !note.favorite})),
              Tooltip(message: 'Move to trash', child: TextButton(onPressed: _trash, child: const Text('Delete'))),
            ],
            const SizedBox(width: 10),
          ],
        ),
        body: note == null && !_leaving ? const EmptyState(BirdPose.perch, 'This note is gone', 'It was deleted somewhere else.') : SafeArea(top: false, child: WebViewWidget(controller: _web)),
      ),
    );
  }
}
