import 'dart:typed_data';

const lpdcMetadataSeed = 38545;
const lpdcMessageSeed = 785465;

void gaussJordan(
  List<int> matrixA,
  int wc,
  int wr,
  int capacity,
  int matrixRank,
  void Function(int r) setMatrixRank,
  bool encode,
) {
  var loop = 0;
  int nbPcb;
  if (wr < 4) {
    nbPcb = capacity ~/ 2;
  } else {
    nbPcb = capacity ~/ wr * wc;
  }

  final offset = (capacity / 32).ceil();

  final matrixH = Uint32List(offset * nbPcb);
  for (var i = 0; i < offset * nbPcb; i++) {
    matrixH[i] = matrixA[i];
  }

  final columnArrangement = Uint32List(capacity);
  final processedColumn = List<bool>.filled(capacity, false);
  final zeroLinesNb = Uint32List(nbPcb);
  final swapCol = Uint32List(2 * capacity);

  var zeroLines = 0;

  for (var i = 0; i < nbPcb; i++) {
    var pivotColumn = capacity + 1;
    final rowBase = offset * i;
    search:
    for (var w = 0; w < offset; w++) {
      final word = matrixH[rowBase + w];
      if (word == 0) continue;
      final wordBase = w * 32;
      final maxBit = capacity - wordBase < 32 ? capacity - wordBase : 32;
      for (var b = 0; b < maxBit; b++) {
        if ((word >> (31 - b)) & 1 == 1) {
          pivotColumn = wordBase + b;
          break search;
        }
      }
    }
    if (pivotColumn < capacity) {
      processedColumn[pivotColumn] = true;
      columnArrangement[pivotColumn] = i;
      if (pivotColumn >= nbPcb) {
        swapCol[2 * loop] = pivotColumn;
        loop++;
      }

      final offIndex = pivotColumn ~/ 32;
      final offIndex1 = pivotColumn % 32;
      for (var j = 0; j < nbPcb; j++) {
        if (((matrixH[offIndex + j * offset] >> (31 - offIndex1)) & 1) == 1 &&
            j != i) {
          //subtract pivot row GF(2)
          for (var k = 0; k < offset; k++) {
            matrixH[k + offset * j] ^= matrixH[k + offset * i];
          }
        }
      }
    } else //zero line
    {
      zeroLinesNb[zeroLines] = i;
      zeroLines++;
    }
  }

  final rank = nbPcb - zeroLines;
  setMatrixRank.call(rank);
  var loop2 = 0;
  for (var i = rank; i < nbPcb; i++) {
    if (columnArrangement[i] > 0) {
      for (var j = 0; j < nbPcb; j++) {
        if (processedColumn[j] == false) {
          columnArrangement[j] = columnArrangement[i];
          columnArrangement[i] = 0;
          processedColumn[j] = true;
          processedColumn[i] = false;
          swapCol[2 * loop] = i;
          swapCol[2 * loop + 1] = j;
          columnArrangement[i] = j;
          loop++;
          loop2++;
          break;
        }
      }
    }
  }

  var loop1 = 0;
  for (var kl = 0; kl < nbPcb; kl++) {
    if (processedColumn[kl] == false && loop1 < loop - loop2) {
      columnArrangement[kl] = columnArrangement[swapCol[2 * loop1]];
      processedColumn[kl] = true;
      swapCol[2 * loop1 + 1] = kl;
      loop1++;
    }
  }

  loop1 = 0;
  for (var kl = 0; kl < nbPcb; kl++) {
    if (processedColumn[kl] == false) {
      columnArrangement[kl] = zeroLinesNb[loop1];
      loop1++;
    }
  }
  //rearrange matrixH if encoder and store it in matrixA
  //rearrange matrixA if decoder
  if (encode) {
    for (var i = 0; i < nbPcb; i++) {
      matrixA.setRange(
        i * offset,
        i * offset + offset,
        matrixH,
        columnArrangement[i] * offset,
      );
    }

    //swap columns
    var tmp = 0;
    for (var i = 0; i < loop; i++) {
      for (var j = 0; j < nbPcb; j++) {
        tmp ^=
            (-((matrixA[swapCol[2 * i] ~/ 32 + j * offset] >>
                        (31 - swapCol[2 * i] % 32)) &
                    1) ^
                tmp) &
            (1 << 0);
        matrixA[swapCol[2 * i] ~/ 32 + j * offset] ^=
            (-((matrixA[swapCol[2 * i + 1] ~/ 32 + j * offset] >>
                        (31 - swapCol[2 * i + 1] % 32)) &
                    1) ^
                matrixA[swapCol[2 * i] ~/ 32 + j * offset]) &
            (1 << (31 - swapCol[2 * i] % 32));
        matrixA[swapCol[2 * i + 1] ~/ 32 + offset * j] ^=
            (-((tmp >> 0) & 1) ^
                matrixA[swapCol[2 * i + 1] ~/ 32 + offset * j]) &
            (1 << (31 - swapCol[2 * i + 1] % 32));
      }
    }
  } else {
    //    memcpy(matrixH,matrixA,offset*nb_pcb*sizeof(jab_int32));
    for (var i = 0; i < nbPcb; i++) {
      matrixH.setRange(
        i * offset,
        i * offset + offset,
        matrixA,
        columnArrangement[i] * offset,
      );
    }

    //swap columns
    var tmp = 0;
    for (var i = 0; i < loop; i++) {
      for (var j = 0; j < nbPcb; j++) {
        tmp ^=
            (-((matrixH[swapCol[2 * i] ~/ 32 + j * offset] >>
                        (31 - swapCol[2 * i] % 32)) &
                    1) ^
                tmp) &
            (1 << 0);
        matrixH[swapCol[2 * i] ~/ 32 + j * offset] ^=
            (-((matrixH[swapCol[2 * i + 1] ~/ 32 + j * offset] >>
                        (31 - swapCol[2 * i + 1] % 32)) &
                    1) ^
                matrixH[swapCol[2 * i] ~/ 32 + j * offset]) &
            (1 << (31 - swapCol[2 * i] % 32));
        matrixH[swapCol[2 * i + 1] ~/ 32 + offset * j] ^=
            (-((tmp >> 0) & 1) ^
                matrixH[swapCol[2 * i + 1] ~/ 32 + offset * j]) &
            (1 << (31 - swapCol[2 * i + 1] % 32));
      }
    }
    matrixA.setRange(0, offset * nbPcb, matrixH);
  }
}

List<int> createGeneratorMatrix(List<int> matrixA, int capacity, int pn) {
  final effwidth = (pn / 32).ceil() * 32;
  final offset = (pn / 32).ceil();
  final offsetCap = (capacity / 32).ceil();
  //create G [I C]
  //remember matrixA is now A = [I CT], now use it and create G=[CT
  //                                                 I ]
  final G = Uint32List(offset * capacity);

  //fill identity matrix
  for (var i = 0; i < pn; i++) {
    G[(capacity - pn + i) * offset + i ~/ 32] |= 1 << (31 - i % 32);
  }

  //copy CT matrix from A to G
  var matrixIndex = capacity - pn;
  var loop = 0;

  for (var i = 0; i < (capacity - pn) * effwidth; i++) {
    if (matrixIndex >= capacity) {
      loop++;
      matrixIndex = capacity - pn;
    }
    if (i % effwidth < pn) {
      G[i ~/ 32] ^=
          (-((matrixA[matrixIndex ~/ 32 + offsetCap * loop] >>
                      (31 - matrixIndex % 32)) &
                  1) ^
              G[i ~/ 32]) &
          (1 << (31 - i % 32));
      matrixIndex++;
    }
  }
  return G;
}
