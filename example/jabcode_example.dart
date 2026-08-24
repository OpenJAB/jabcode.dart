import 'package:jabcode/jabcode.dart';

void main() {
  final now = DateTime.now();
  final encode = JabEncode(colorNumber: 8, symbolNumber: 1)
    ..encode(JabDataString("Hello, world!"));
  print("Encoding took: ${DateTime.now().difference(now).inMilliseconds} ms");
}
