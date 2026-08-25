import 'dart:io';

import 'package:jabcode/jabcode.dart';

void main() async {
  print("Starting JabCode encoding example...");
  final data = File("${Platform.script.resolve(".").toFilePath()}/example.txt")
      .readAsStringSync();
  final encoder = JabEncode(
    colorNumber: 8,
    symbolNumber: 61,
    symbolVersions: List.filled(61, Vector2.all(1)),
    symbolEccLevels: List.filled(61, 10),
    symbolPositions: List.generate(61, (i) => i),
  );

  final stopwatch = Stopwatch()..start();
  final times = <int>[];
  for (var i = 0; i < 20; i++) {
    stopwatch
      ..reset()
      ..start();
    final encode = await encoder.encode(JabDataString(data));
    File("${Platform.script.resolve(".").toFilePath()}/example.png")
      ..createSync(recursive: true)
      ..writeAsBytesSync(await encode.encodePng());
    times.add((stopwatch..stop()).elapsedMilliseconds);
  }
  print(
    "Average encoding time: ${times.fold(0, (a, b) => a + b) ~/ times.length} ms (over ${times.length} runs)",
  );
  print(
    "Average in latter 60%: ${times.sublist((times.length * 0.4).floor()).fold(0, (a, b) => a + b) ~/ times.sublist((times.length * 0.4).floor()).length} ms (over ${times.length - (times.length * 0.4).floor()} runs, first: #${times.asMap().entries.toList().sublist((times.length * 0.4).floor()).first.key + 1})",
  );
  for (var i = 0; i < times.length; i++) {
    print(times[i]);
  }
}
