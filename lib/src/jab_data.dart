import 'dart:convert';
import 'dart:typed_data';

sealed class JabData {
  const JabData();

  Object? get content;
  List<int> get data;

  int get length => data.length;

  @override
  String toString();

  void operator -(other) {}
}

final class JabDataString extends JabData {
  @override
  final String content;

  const JabDataString(this.content);

  @override
  List<int> get data => List.unmodifiable(utf8.encode(content));

  @override
  String toString() {
    final buffer = StringBuffer()
      ..write("JabDataString(")
      ..write("content: $content")
      ..write(")");
    return buffer.toString();
  }
}

final class JabDataBytes extends JabData {
  @override
  final Uint8List content;

  const JabDataBytes(this.content);

  @override
  List<int> get data => List.unmodifiable(content);

  @override
  String toString() {
    final buffer = StringBuffer()
      ..write("JabDataBytes(")
      ..write("content: $content")
      ..write(")");
    return buffer.toString();
  }
}
