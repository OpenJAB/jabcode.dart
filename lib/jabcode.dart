/// A library for generating and decoding JabCode barcodes.
library;

export 'dart:typed_data' show Uint8List;

export 'package:vector_math/vector_math.dart' show Vector2;

export 'src/jab_data.dart';
export 'src/jab_encode.dart';

extension BinaryNumber on int {
  int get b {
    try {
      return int.parse(toRadixString(10), radix: 2);
    } catch (e) {
      throw FormatException("Invalid binary number: $this");
    }
  }
}

extension BinaryList on List<int> {
  List<int> get b => asMap()
      .map((k, v) {
        try {
          return MapEntry(k, v.b);
        } catch (_) {
          throw FormatException(
            "Invalid binary number in list: $v at index $k",
          );
        }
      })
      .values
      .toList();
}
