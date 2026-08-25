import '../jabcode.dart';
import 'pseudo_random.dart';

const interleaveSeed = 226759;

void interleaveData(JabDataBytes data) {
  setSeed(interleaveSeed);
  final content = data.content;
  for (var i = 0; i < data.length; i++) {
    final pos = (lcg64Temper() / uint32Max * (data.length - i)).toInt();
    final tmp = content[data.length - 1 - i];
    content[data.length - 1 - i] = content[pos];
    content[pos] = tmp;
  }
}

void deinterleaveData(JabData data) {
  final index = List<int>.generate(data.length, (i) => i);
  //interleave index
  setSeed(interleaveSeed);
  for (var i = 0; i < data.length; i++) {
    final pos = (lcg64Temper() / uint32Max * (data.length - i)).toInt();
    final tmp = index[data.length - 1 - i];
    index[data.length - 1 - i] = index[pos];
    index[pos] = tmp;
  }
  //deinterleave data
  final tmpData = List<int>.filled(data.length, 0)
    ..setRange(0, data.length, data.data);
  for (var i = 0; i < data.length; i++) {
    data.data[index[i]] = tmpData[i];
  }
}
