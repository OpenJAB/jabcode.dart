import 'dart:io';

import 'package:jabcode/jabcode.dart';

void main() {
  print("Jabcode Example");
  final now = DateTime.now();
  final encode = JabEncode(
    colorNumber: 8,
    symbolNumber: 5,
    symbolVersions: [
      Vector2(1, 1),
      Vector2(1, 32),
      Vector2(1, 32),
      Vector2(32, 1),
      Vector2(32, 1),
    ],
    symbolPositions: [0, 1, 2, 3, 4],
  ).encode(JabDataString("Hello, world!"));
  print("Generating took: ${elapsed(now)} ms");
  File("${Platform.script.resolve(".").toFilePath()}/example.png")
    ..createSync(recursive: true)
    ..writeAsBytesSync(encode.encodePng());
  print("Encoding took: ${elapsed(now)} ms in total");
}

String elapsed(DateTime now) =>
    DateTime.now().difference(now).inMilliseconds.toString();
