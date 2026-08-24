import 'dart:io';

import 'package:jabcode/jabcode.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  print("Jabcode Example");
  final now = DateTime.now();
  final encode = JabEncode(
    colorNumber: 8,
    symbolNumber: 1,
    // symbolVersions: [Vector2(1, 1), Vector2(1, 1)],
    // symbolPositions: [0, 1],
  ).encode(JabDataString("Hello, world!"));
  File("${Platform.script.resolve(".").toFilePath()}/example.png")
    ..createSync(recursive: true)
    ..writeAsBytesSync(encode.encodePng());
  print("Encoding took: ${DateTime.now().difference(now).inMilliseconds} ms");
}
