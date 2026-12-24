import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The words on each page, in the order they were drawn. Reads only what the
/// `pdf` package writes: one object after another, one word at a time, with a
/// table from glyph to letter for each font.
List<String> readPdf(Uint8List bytes) {
  final file = latin1.decode(bytes);
  final objects = <String, String>{};
  for (final m in RegExp(
    r'^(\d+) 0 obj\n(.*?)(?:endobj|stream\n)',
    multiLine: true,
    dotAll: true,
  ).allMatches(file)) {
    final head = m[2]!;
    final length = RegExp(r'/Length (\d+)').firstMatch(head);
    objects[m[1]!] = head.contains('/FlateDecode') && !head.contains('/Length1')
        ? latin1.decode(
            zlib.decode(bytes.sublist(m.end, m.end + int.parse(length![1]!))),
          )
        : head;
  }
  final letters = {
    for (final o in objects.values)
      if (RegExp(r'/Name(/F\d+).*/ToUnicode (\d+)', dotAll: true).firstMatch(o)
          case final font?)
        font[1]!: {
          for (final m in RegExp(
            r'<(\w{4})> <(\w+)>\n',
          ).allMatches(objects[font[2]]!))
            m[1]!.toLowerCase(): String.fromCharCode(
              int.parse(m[2]!, radix: 16),
            ),
        },
  };
  return [
    for (final o in objects.values)
      if (RegExp(r'/Type/Page/.*/Contents (\d+)', dotAll: true).firstMatch(o)
          case final page?)
        [
          for (final m in RegExp(
            r'(/F\d+) [^\[]*\[<(\w+)>',
          ).allMatches(objects[page[1]]!))
            [
              for (final g in RegExp('.{4}').allMatches(m[2]!))
                letters[m[1]]![g[0]!.toLowerCase()],
            ].join(),
        ].join(' '),
  ];
}
