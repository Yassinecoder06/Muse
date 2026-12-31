import 'dart:ui';

/// The palette of the web; the names follow light and dark. #rrggbb stays as it is.
const boardColors = ['ink', 'gray', 'red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'pink'];

double _num(Object? v, [double or = 0]) => (v as num?)?.toDouble() ?? or;

/// One thing on a board, over the JSON Muse sends (server/src/services/boards/scene.ts).
/// Never changed in place: what did not change stays the same object, and is not drawn again.
class El {
  El(this.json);
  final Map<String, dynamic> json;

  factory El.box(String type, String id, double z, Rect r, {Map<String, dynamic> look = const {}}) => El({..._base, ...look, 'id': id, 'type': type, 'z': z, ..._rect(r), if (_texts.contains(type)) 'text': '', if (_texts.contains(type)) 'size': look['size'] ?? 20});
  factory El.line(String type, String id, double z, List<Offset> points, {Map<String, dynamic> look = const {}}) =>
      El({..._base, ...look, 'id': id, 'type': type, 'z': z, 'fill': null, 'points': pairs(points), if (type != 'freehand') ...{'from': null, 'to': null, 'text': '', 'size': 16}}..removeWhere((k, _) => type == 'freehand' && k == 'size'));

  static const _base = {'stroke': 'ink', 'fill': null, 'width': 2, 'rough': 1, 'seed': 1, 'group': null};
  static const _texts = {'rectangle', 'ellipse', 'diamond', 'text'};
  static double _r(double v) => (v * 100).round() / 100;
  static Map<String, dynamic> _rect(Rect r) => {'x': _r(r.left), 'y': _r(r.top), 'w': _r(r.width), 'h': _r(r.height)};
  static List<List<double>> pairs(List<Offset> points) => [for (final p in points) [_r(p.dx), _r(p.dy)]];

  String get id => json['id'] as String;
  String get type => json['type'] as String;
  double get z => _num(json['z']);
  String get stroke => json['stroke'] as String? ?? 'ink';
  String? get fill => json['fill'] as String?;
  double get width => _num(json['width'], 2);
  double get rough => _num(json['rough'], 1);
  int get seed => (json['seed'] as num?)?.toInt() ?? 1;
  String? get group => json['group'] as String?;
  String get text => json['text'] as String? ?? '';
  double get size => _num(json['size'], 20);
  String? get from => json['from'] as String?;
  String? get to => json['to'] as String?;
  String get src => json['src'] as String? ?? '';
  (String kind, String id) get ref => ((json['ref'] as Map)['kind'] as String, (json['ref'] as Map)['id'] as String);

  bool get isBox => json.containsKey('w');
  bool get isLine => type == 'line' || type == 'arrow';
  bool get isShape => type == 'rectangle' || type == 'ellipse' || type == 'diamond';
  bool get hasText => _texts.contains(type) || isLine;

  late final List<Offset> points = [for (final p in json['points'] as List? ?? const []) Offset(_num((p as List)[0]), _num(p[1]))];

  /// The space it takes on the board.
  late final Rect bounds = isBox ? Rect.fromLTWH(_num(json['x']), _num(json['y']), _num(json['w']), _num(json['h'])) : boundsOfPoints(points);

  El but(Map<String, dynamic> change) => El({...json, ...change});
  El at(Rect r) => but(_rect(r));
  El through(List<Offset> points) => but({'points': pairs(points)});
}

Rect boundsOfPoints(List<Offset> points) {
  if (points.isEmpty) return Rect.zero;
  var l = points[0].dx, t = points[0].dy, r = l, b = t;
  for (final p in points) {
    if (p.dx < l) l = p.dx;
    if (p.dx > r) r = p.dx;
    if (p.dy < t) t = p.dy;
    if (p.dy > b) b = p.dy;
  }
  return Rect.fromLTRB(l, t, r, b);
}

/// What a board says, for search.
String boardText(Iterable<El> elements) => [for (final e in elements) if (e.text.trim().isNotEmpty) e.text.trim()].join('\n');

/// A board in the list. Its elements are read only when it is shown.
class Board {
  Board(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get title => (json['title'] as String? ?? '').trim();
  int get revision => (json['revision'] as num?)?.toInt() ?? -1;
  String get text => json['text'] as String? ?? '';
  DateTime get updated => DateTime.tryParse(json['updated_at'] as String? ?? '')?.toLocal() ?? DateTime(2000);
}
