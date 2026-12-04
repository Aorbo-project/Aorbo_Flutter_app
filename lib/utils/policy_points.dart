// Organiser policy text as separate points (owner, 4 Dec 2026: "long content ... view all, expand / compress").
// Organisers type numbered lines ("1. ..."), bullets, all of it on one line, or plain paragraphs.
// Each point comes back without its number or bullet; the page numbers them itself.
final _marker = RegExp(r'^\s*(\d{1,2}[.)]|[-•*–])\s*');

List<String> policyPoints(String? text) {
  final raw = (text ?? '').replaceAll('\r', '').trim();
  if (raw.isEmpty) return const [];

  var lines = raw.split('\n').where((l) => l.trim().isNotEmpty).toList();
  // Everything on one line ("1. ... 2. ..."): split before each number.
  if (lines.length == 1) lines = raw.split(RegExp(r'\s+(?=\d{1,2}[.)]\s)'));

  // Numbered or bulleted text: a line without a number or bullet belongs to the point above it.
  final marked = lines.any((l) => _marker.hasMatch(l));
  final points = <String>[];
  for (final line in lines) {
    final hasMarker = _marker.hasMatch(line);
    final clean = line.replaceFirst(_marker, '').trim();
    if (clean.isEmpty) continue;
    if (marked && !hasMarker && points.isNotEmpty) {
      points[points.length - 1] = '${points.last} $clean';
    } else {
      points.add(clean);
    }
  }
  return points;
}
