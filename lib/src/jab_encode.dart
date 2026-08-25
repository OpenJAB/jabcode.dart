import 'dart:developer' as developer;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:vector_math/vector_math.dart';

import 'interleave.dart';
import 'jab_data.dart';
import 'jab_return.dart';
import 'jabcode_constants.dart';
import 'ldpc.dart';
import 'mask.dart';
import 'pseudo_random.dart';

typedef JabPalettePair = ({int r, int g, int b});

class JabEncode {
  final int colorNumber;
  final int symbolNumber;

  final int moduleSize;
  final int masterSymbolWidth;
  final int masterSymbolHeight;

  final Set<JabPalettePair> palette;
  final List<Vector2> symbolVersions;
  final List<int> symbolEccLevels;
  final List<int> symbolPositions;
  final List<JabSymbol> symbols;

  static bool fTestMode = false;

  factory JabEncode({
    required int colorNumber,
    required int symbolNumber,
    int? moduleSize,
    int? masterSymbolWidth,
    int? masterSymbolHeight,
    List<Vector2>? symbolVersions,
    List<int>? symbolEccLevels,
    List<int>? symbolPositions,
  }) {
    if (!{4, 8, 16, 32, 64, 128, 256}.contains(colorNumber)) {
      throw ArgumentError.value(
        colorNumber,
        "colorNumber",
        "Color number must be 4, 8, 16, 32, 64, 128, or 256",
      );
    } else if (symbolNumber < 1 || symbolNumber > maxSymbolNumber) {
      throw ArgumentError.value(
        symbolNumber,
        "symbolNumber",
        "Symbol number must be between 1 and $maxSymbolNumber",
      );
    } else if (moduleSize != null && moduleSize <= 0) {
      throw ArgumentError.value(
        moduleSize,
        "moduleSize",
        "Module size must be greater than 0",
      );
    } else if (masterSymbolWidth != null && masterSymbolWidth <= 0) {
      throw ArgumentError.value(
        masterSymbolWidth,
        "masterSymbolWidth",
        "Master symbol width must be greater than 0",
      );
    } else if (masterSymbolHeight != null && masterSymbolHeight <= 0) {
      throw ArgumentError.value(
        masterSymbolHeight,
        "masterSymbolHeight",
        "Master symbol height must be greater than 0",
      );
    } else if (symbolVersions?.any(
          (version) =>
              version.x < 1 ||
              version.x > 32 ||
              version.y < 1 ||
              version.y > 32,
        ) ??
        false) {
      throw ArgumentError.value(
        symbolVersions,
        "symbolVersions",
        "Symbol versions must be between 1 and 32 for both x and y",
      );
    } else if (symbolVersions != null &&
        symbolVersions.length != symbolNumber) {
      throw ArgumentError.value(
        symbolVersions,
        "symbolVersions",
        "Symbol versions must have the same length as symbolNumber ($symbolNumber), but got ${symbolVersions.length}",
      );
    } else if (symbolEccLevels?.any((ecc) => ecc < 0 || ecc > 10) ?? false) {
      throw ArgumentError.value(
        symbolEccLevels,
        "symbolEccLevels",
        "Symbol ECC levels must be between 0 and 10",
      );
    } else if (symbolEccLevels != null &&
        symbolEccLevels.length != symbolNumber) {
      throw ArgumentError.value(
        symbolEccLevels,
        "symbolEccLevels",
        "Symbol ECC levels must have the same length as symbolNumber ($symbolNumber), but got ${symbolEccLevels.length}",
      );
    } else if (symbolPositions?.any(
          (position) => position < 0 || position >= maxSymbolNumber,
        ) ??
        false) {
      throw ArgumentError.value(
        symbolPositions,
        "symbolPositions",
        "Symbol positions must be between 0 and ${maxSymbolNumber - 1}",
      );
    } else if (symbolPositions != null &&
        symbolPositions.length != symbolNumber) {
      throw ArgumentError.value(
        symbolPositions,
        "symbolPositions",
        "Symbol positions must have the same length as symbolNumber ($symbolNumber), but got ${symbolPositions.length}",
      );
    }

    return JabEncode._(
      colorNumber: colorNumber,
      symbolNumber: symbolNumber,
      moduleSize: moduleSize ?? defaultModuleSize,
      masterSymbolWidth: masterSymbolWidth ?? 0,
      masterSymbolHeight: masterSymbolHeight ?? 0,
      palette: JabEncode._defaultPalette(colorNumber),
      symbolVersions:
          symbolVersions ?? List.generate(symbolNumber, (_) => Vector2.zero()),
      symbolEccLevels: symbolEccLevels ?? List.filled(symbolNumber, 0),
      symbolPositions: symbolPositions ?? List.filled(symbolNumber, 0),
      symbols: List.generate(symbolNumber, (_) => JabSymbol._empty()),
    ).._initSymbols();
  }

  factory JabEncode.withDefaults() =>
      JabEncode(colorNumber: 8, symbolNumber: 1);

  @override
  String toString() {
    final buffer = StringBuffer()
      ..write("JabEncode(")
      ..write("colorNumber: $colorNumber")
      ..write(", symbolNumber: $symbolNumber")
      ..write(", moduleSize: $moduleSize")
      ..write(", masterSymbolWidth: $masterSymbolWidth")
      ..write(", masterSymbolHeight: $masterSymbolHeight")
      ..write(", palette: $palette")
      ..write(", symbolVersions: $symbolVersions")
      ..write(", symbolErrorCorrectionLevels: $symbolEccLevels")
      ..write(", symbolPositions: $symbolPositions")
      ..write(", symbols: $symbols")
      ..write(")");
    return buffer.toString();
  }

  const JabEncode._({
    required this.colorNumber,
    required this.symbolNumber,
    required this.moduleSize,
    required this.masterSymbolWidth,
    required this.masterSymbolHeight,
    required this.palette,
    required this.symbolVersions,
    required this.symbolEccLevels,
    required this.symbolPositions,
    required this.symbols,
  }) : assert(
         colorNumber > 0 && symbolNumber > 0,
         "All numeric parameters must be greater than 0.",
       );

  static Set<JabPalettePair> _defaultPalette(int colorNumber) {
    final palette = <JabPalettePair>{};
    if (colorNumber == 4) {
      palette
        ..add(jabDefaultPalette.elementAt(0)) //  black
        ..add(jabDefaultPalette.elementAt(5)) //  magenta
        ..add(jabDefaultPalette.elementAt(6)) //  yellow
        ..add(jabDefaultPalette.elementAt(3)); // cyan
    } else if (colorNumber == 8) {
      palette.addAll(jabDefaultPalette);
    } else {
      palette.addAll(_genColorPalette(colorNumber));
    }
    return palette;
  }

  static Set<JabPalettePair> _genColorPalette(int colorNumber) {
    final palette = <JabPalettePair>[];

    late final int vr;
    late final int vg;
    late final int vb;
    switch (colorNumber) {
      case 16:
        vr = 4;
        vg = 2;
        vb = 2;
      case 32:
        vr = 4;
        vg = 4;
        vb = 2;
      case 64:
        vr = 4;
        vg = 4;
        vb = 4;
      case 128:
        vr = 8;
        vg = 4;
        vb = 4;
      case 256:
        vr = 8;
        vg = 8;
        vb = 4;
      default:
        throw StateError(
          "Unsupported color number: $colorNumber. Supported values are 16, 32, 64, 128, and 256.",
        );
    }

    final dr = (vr - 1) == 3 ? 85 : 256 / (vr - 1);
    final dg = (vg - 1) == 3 ? 85 : 256 / (vg - 1);
    final db = (vb - 1) == 3 ? 85 : 256 / (vb - 1);

    for (var i = 0; i < vr; i++) {
      final r = math.min((dr * i).toInt(), 255);
      for (var j = 0; j < vg; j++) {
        final g = math.min((dg * j).toInt(), 255);
        for (var k = 0; k < vb; k++) {
          final b = math.min((db * k).toInt(), 255);
          palette.add((r: r, g: g, b: b));
        }
      }
    }

    return palette.toSet();
  }

  void _initSymbols() {
    //check all information for multi-symbol code are valid
    if (symbolNumber > 1) {
      for (var i = 0; i < symbolNumber; i++) {
        if (symbolVersions[i].x < 1 ||
            symbolVersions[i].x > 32 ||
            symbolVersions[i].y < 1 ||
            symbolVersions[i].y > 32) {
          throw JabReturnException("Incorrect symbol version for symbol $i");
        } else if (symbolPositions[i] < 0 ||
            symbolPositions[i] > maxSymbolNumber) {
          throw JabReturnException("Incorrect symbol position for symbol $i");
        }
      }
    }
    //move the master symbol to the first
    if (symbolNumber > 1 && symbolPositions[0] != 0) {
      for (var i = 0; i < symbolNumber; i++) {
        if (symbolPositions[i] == 0) {
          final tmpPosition = symbolPositions[i];
          symbolPositions[i] = symbolPositions[0];
          symbolPositions[0] = tmpPosition;

          final tmpVersionX = symbolVersions[i].x;
          final tmpVersionY = symbolVersions[i].y;
          symbolVersions[i] = Vector2(symbolVersions[0].x, symbolVersions[0].y);
          symbolVersions[0] = Vector2(tmpVersionX, tmpVersionY);

          final tmpEccLevel = symbolEccLevels[i];
          symbolEccLevels[i] = symbolEccLevels[0];
          symbolEccLevels[0] = tmpEccLevel;
          break;
        }
      }
    }
    //if no master symbol exists in multi-symbol code
    if (symbolNumber > 1 && symbolPositions[0] != 0) {
      throw JabReturnException("Master symbol missing");
    }
    //if only one symbol but its position is not 0 - set to zero. Everything else makes no sense.
    if (symbolNumber == 1 && symbolPositions[0] != 0) {
      symbolPositions[0] = 0;
    }
    //check if a symbol position is used twice
    for (var i = 0; i < symbolNumber - 1; i++) {
      for (var j = i + 1; j < symbolNumber; j++) {
        if (symbolPositions[i] == symbolPositions[j]) {
          throw JabReturnException(
            "Duplicate symbol position for symbols $i and $j",
          );
        }
      }
    }
    //assign docked symbols to their hosts
    _assignDockedSymbols();
    //check if the docked symbol size matches the docked side of its host
    _checkDockedSymbolSize();
    //set symbol index and symbol side size
    for (var i = 0; i < symbolNumber; i++) {
      //set symbol index
      symbols[i].index = i;
      //set symbol side size
      symbols[i].sideSize.x = versionToSize(symbolVersions[i].x);
      symbols[i].sideSize.y = versionToSize(symbolVersions[i].y);
    }
  }

  void _swapSymbols(int index1, int index2) {
    final tmpPosition = symbolPositions[index1];
    symbolPositions[index1] = symbolPositions[index2];
    symbolPositions[index2] = tmpPosition;

    final tmpVersion = symbolVersions[index1];
    symbolVersions[index1] = symbolVersions[index2];
    symbolVersions[index2] = tmpVersion;

    final tmpEccLevel = symbolEccLevels[index1];
    symbolEccLevels[index1] = symbolEccLevels[index2];
    symbolEccLevels[index2] = tmpEccLevel;

    final tmpSymbol = symbols[index1];
    symbols[index1] = symbols[index2];
    symbols[index2] = tmpSymbol;
  }

  void _assignDockedSymbols() {
    //initialize host and slaves
    for (var i = 0; i < symbolNumber; i++) {
      //initialize symbol host index
      symbols[i].host = -1;
      //initialize symbol's slave index
      for (var j = 0; j < 4; j++) {
        symbols[i].slaves[j] = 0; //0:no slave
      }
    }
    //assign docked symbols
    var assignedSlaveIndex = 1;
    for (
      var i = 0;
      i < symbolNumber - 1 && assignedSlaveIndex < symbolNumber;
      i++
    ) {
      for (var j = 0; j < 4 && assignedSlaveIndex < symbolNumber; j++) {
        for (
          var k = i + 1;
          k < symbolNumber && assignedSlaveIndex < symbolNumber;
          k++
        ) {
          if (symbols[k].host == -1) {
            final hpos = symbolPositions[i];
            final spos = symbolPositions[k];
            var slaveFound = false;
            switch (j) {
              case 0: //top
                if (jabSymbolPos[hpos].x == jabSymbolPos[spos].x &&
                    jabSymbolPos[hpos].y - 1 == jabSymbolPos[spos].y) {
                  symbols[i].slaves[0] = assignedSlaveIndex;
                  symbols[k].slaves[1] = -1; //-1:host position
                  slaveFound = true;
                }
              case 1: //bottom
                if (jabSymbolPos[hpos].x == jabSymbolPos[spos].x &&
                    jabSymbolPos[hpos].y + 1 == jabSymbolPos[spos].y) {
                  symbols[i].slaves[1] = assignedSlaveIndex;
                  symbols[k].slaves[0] = -1;
                  slaveFound = true;
                }
              case 2: //left
                if (jabSymbolPos[hpos].y == jabSymbolPos[spos].y &&
                    jabSymbolPos[hpos].x - 1 == jabSymbolPos[spos].x) {
                  symbols[i].slaves[2] = assignedSlaveIndex;
                  symbols[k].slaves[3] = -1;
                  slaveFound = true;
                }
              case 3: //right
                if (jabSymbolPos[hpos].y == jabSymbolPos[spos].y &&
                    jabSymbolPos[hpos].x + 1 == jabSymbolPos[spos].x) {
                  symbols[i].slaves[3] = assignedSlaveIndex;
                  symbols[k].slaves[2] = -1;
                  slaveFound = true;
                }
            }
            if (slaveFound) {
              _swapSymbols(k, assignedSlaveIndex);
              symbols[assignedSlaveIndex].host = i;
              assignedSlaveIndex++;
            }
          }
        }
      }
    }
    //check if there is undocked symbol
    for (var i = 1; i < symbolNumber; i++) {
      if (symbols[i].host == -1) {
        throw JabReturnException(
          "Slave symbol at position ${symbolPositions[i]} has no host",
        );
      }
    }
  }

  void _checkDockedSymbolSize() {
    for (var i = 0; i < symbolNumber; i++) {
      for (var j = 0; j < 4; j++) {
        final slaveIndex = symbols[i].slaves[j];
        if (slaveIndex > 0) {
          int hpos = symbolPositions[i];
          int spos = symbolPositions[slaveIndex];
          int xDiff =
              jabSymbolPos[hpos].x.toInt() - jabSymbolPos[spos].x.toInt();
          int yDiff =
              jabSymbolPos[hpos].y.toInt() - jabSymbolPos[spos].y.toInt();

          if (xDiff == 0 &&
              symbolVersions[i].x != symbolVersions[slaveIndex].x) {
            throw JabReturnException(
              "Slave symbol at position $spos has different side version in X direction as its host symbol at position $hpos",
            );
          }
          if (yDiff == 0 &&
              symbolVersions[i].y != symbolVersions[slaveIndex].y) {
            throw JabReturnException(
              "Slave symbol at position $spos has different side version in Y direction as its host symbol at position $hpos",
            );
          }
        }
      }
    }
  }

  JabBitmap encodeSync(JabData data) {
    if (data.data.isEmpty) {
      throw JabReturnException("No input data specified!");
    }

    _prepareEncoding(data);

    //encode each symbol in turn
    for (var i = 0; i < symbolNumber; i++) {
      //error correction for data
      final eccEncodedData = _encodeLDPC(symbols[i].data!, symbols[i].wcwr);
      //interleave
      interleaveData(eccEncodedData);
      //create Matrix
      _createMatrix(i, eccEncodedData);
    }

    return _finishEncoding();
  }

  Future<JabBitmap> encode(JabData data) async {
    if (data.data.isEmpty) {
      throw JabReturnException("No input data specified!");
    }

    _prepareEncoding(data);

    //encode each symbol in turn - each symbol's data/metadata is already
    //finalized at this point and independent of the others, so for multi-symbol
    //codes run them concurrently across isolates instead of one at a time
    //(single-symbol codes stay inline to avoid isolate spawn overhead for the
    //common case).
    if (symbolNumber > 1) {
      final results = await Future.wait([
        for (var i = 0; i < symbolNumber; i++) _encodeSymbolMatrix(i),
      ]);
      for (var i = 0; i < symbolNumber; i++) {
        symbols[i].matrix = results[i].$1;
        symbols[i].dataMap = results[i].$2;
      }
    } else {
      for (var i = 0; i < symbolNumber; i++) {
        final eccEncodedData = _encodeLDPC(symbols[i].data!, symbols[i].wcwr);
        interleaveData(eccEncodedData);
        _createMatrix(i, eccEncodedData);
      }
    }

    return _finishEncoding();
  }

  Future<(List<int>, List<int>)> _encodeSymbolMatrix(int index) =>
      Isolate.run(() {
        final eccEncodedData = _encodeLDPC(
          symbols[index].data!,
          symbols[index].wcwr,
        );
        interleaveData(eccEncodedData);
        _createMatrix(index, eccEncodedData);
        return (symbols[index].matrix!, symbols[index].dataMap!);
      });

  void _prepareEncoding(JabData data) {
    //get the optimal encoded length and encoding sequence
    final (encodeSeq, encodedLength) = _analyzeInputData(data);
    //encode data using optimal encoding modes
    final encodedData = _encodeData(data, encodedLength, encodeSeq);
    //set master symbol version if not given
    if (symbolNumber == 1 &&
        (symbolVersions[0].x == 0 || symbolVersions[0].y == 0)) {
      _setMasterSymbolVersion(encodedData);
    }
    //set metadata for slave symbols
    _setSlaveMetadata();
    //assign encoded data into symbols
    _fitDataIntoSymbols(encodedData);
    //set master metadata
    if (!_isDefaultMode()) {
      _encodeMasterMetadata();
    }
  }

  JabBitmap _finishEncoding() {
    //mask all symbols in the code
    final cp = _getCodePara();
    if (_isDefaultMode()) //default mode
    {
      _maskSymbols(defaultMaskingReference, null, null);
    } else {
      final maskReference = _maskCode(cp);
      developer.debugger(
        when: fTestMode,
        message: "Mask reference: $maskReference",
      );
      if (maskReference != defaultMaskingReference) {
        //re-encode PartII of master symbol metadata
        _updateMasterMetadataPartII(maskReference);
        //update the masking reference in master symbol metadata
        _placeMasterMetadataPartII();
      }
    }

    //create the code bitmap
    return _createBitmap(cp);
  }

  (List<int>, int) _analyzeInputData(JabData input) {
    var encodeSeqLength = encMax;
    final halfEncMax = encMax ~/ 2;

    final currSeqLen = List<int>.filled((input.length + 2) * 14, 0);
    final prevMode = List<int>.filled((2 * input.length + 2) * 14, halfEncMax);

    final switchMode = List<int>.filled(28, halfEncMax);
    final tempSwitchMode = List<int>.filled(28, halfEncMax);

    //calculate the shortest encoding sequence
    //initialize start in upper case mode; no previous mode available
    for (var k = 0; k < 7; k++) {
      currSeqLen[k] = currSeqLen[k + 7] = encMax;
      prevMode[k] = prevMode[k + 7] = encMax;
    }

    currSeqLen[0] = 0;
    var jpToNxtChar = 0;
    var confirm = 0;
    var currSeqCounter = 0;
    var isShift = false;
    var nbChar = 0;
    var endOfLoop = input.length;
    var prevModeIndex = 0;

    for (var i = 0; i < endOfLoop; i++) {
      var tmp = input.data[nbChar];
      var tmp1 = 0;
      if (nbChar + 1 < input.length) {
        tmp1 = input.data[nbChar + 1];
      }
      if (tmp < 0) {
        tmp = 256 + tmp;
      }
      if (tmp1 < 0) {
        tmp1 = 256 + tmp1;
      }
      currSeqCounter++;
      for (var j = 0; j < JabEncodeMode.lastGeneral.value; j++) {
        if (jabEncodingTable[tmp][j] > -1 && jabEncodingTable[tmp][j] < 64) {
          //check if character is in encoding table
          currSeqLen[(i + 1) * 14 + j] = currSeqLen[(i + 1) * 14 + j + 7] =
              characterSize[j];
        } else if ((jabEncodingTable[tmp][j] == -18 && tmp1 == 10) ||
            (jabEncodingTable[tmp][j] < -18 && tmp1 == 32)) //read next character to decide if encodalbe in current mode
        {
          currSeqLen[(i + 1) * 14 + j] = currSeqLen[(i + 1) * 14 + j + 7] =
              characterSize[j];
          jpToNxtChar = 1; //jump to next character
        } else {
          //not encodable in this mode
          currSeqLen[(i + 1) * 14 + j] = currSeqLen[(i + 1) * 14 + j + 7] =
              encMax;
        }
      }
      currSeqLen[(i + 1) * 14 + 6] = currSeqLen[(i + 1) * 14 + 13] =
          characterSize[6]; //input sequence can always be encoded by byte mode
      isShift = false;
      for (var j = 0; j < 14; j++) {
        var prev = -1;
        var len =
            currSeqLen[(i + 1) * 14 + j] +
            currSeqLen[i * 14 + j] +
            latchShiftTo[j][j];
        prevMode[currSeqCounter * 14 + j] = j;
        for (var k = 0; k < 14; k++) {
          if ((len >=
                      currSeqLen[(i + 1) * 14 + j] +
                          currSeqLen[i * 14 + k] +
                          latchShiftTo[k][j] &&
                  k < 13) ||
              (k == 13 && prev == j)) {
            len =
                currSeqLen[(i + 1) * 14 + j] +
                currSeqLen[i * 14 + k] +
                latchShiftTo[k][j];
            if (tempSwitchMode[2 * k] == k) {
              prevMode[currSeqCounter * 14 + j] = tempSwitchMode[2 * k + 1];
            } else {
              prevMode[currSeqCounter * 14 + j] = k;
            }
            if (k == 13 && prev == j) {
              prev = -1;
            }
          }
        }
        currSeqLen[(i + 1) * 14 + j] = len;
        //shift back to mode if shift is used
        if (j > 6) {
          if ((currSeqLen[(i + 1) * 14 + prevMode[currSeqCounter * 14 + j]] >
                      len ||
                  (jpToNxtChar == 1 &&
                      currSeqLen[(i + 1) * 14 +
                                  prevMode[currSeqCounter * 14 + j]] +
                              characterSize[(prevMode[currSeqCounter * 14 +
                                      j]) %
                                  7] >
                          len)) &&
              j != 13) {
            var index = prevMode[currSeqCounter * 14 + j];
            var loop = 1;
            while (index > 6 && currSeqCounter - loop >= 0) {
              index = prevMode[(currSeqCounter - loop) * 14 + index];
              loop++;
            }

            currSeqLen[(i + 1) * 14 + index] = len;
            prevMode[(currSeqCounter + 1) * 14 + index] = j;
            switchMode[2 * index] = index;
            switchMode[2 * index + 1] = j;
            isShift = true;
            if (jpToNxtChar == 1 && j == 11) {
              confirm = 1;
              prevModeIndex = index;
            }
          } else if ((currSeqLen[(i + 1) * 14 +
                          prevMode[currSeqCounter * 14 + j]] >
                      len ||
                  (jpToNxtChar == 1 &&
                      currSeqLen[(i + 1) * 14 +
                                  prevMode[currSeqCounter * 14 + j]] +
                              characterSize[prevMode[currSeqCounter * 14 + j] %
                                  7] >
                          len)) &&
              j == 13) {
            currSeqLen[(i + 1) * 14 + prevMode[currSeqCounter * 14 + j]] = len;
            prevMode[(currSeqCounter + 1) * 14 +
                    prevMode[currSeqCounter * 14 + j]] =
                j;
            switchMode[2 * prevMode[currSeqCounter * 14 + j]] =
                prevMode[currSeqCounter * 14 + j];
            switchMode[2 * prevMode[currSeqCounter * 14 + j] + 1] = j;
            isShift = true;
          }
          if (j != 13) {
            currSeqLen[(i + 1) * 14 + j] = encMax;
          } else {
            prev = prevMode[currSeqCounter * 14 + j];
          }
        }
      }
      for (var j = 0; j < 28; j++) {
        tempSwitchMode[j] = switchMode[j];
        switchMode[j] = encMax ~/ 2;
      }

      if (jpToNxtChar == 1 && confirm == 1) {
        for (var j = 0; j <= 2 * JabEncodeMode.lastGeneral.value + 1; j++) {
          if (j != prevModeIndex) {
            currSeqLen[(i + 1) * 14 + j] = encMax;
          }
        }
        nbChar++;
        endOfLoop--;
      }
      jpToNxtChar = 0;
      confirm = 0;
      nbChar++;
    }

    //pick smallest number in last step
    var currentMode = 0;
    for (var j = 0; j <= 2 * JabEncodeMode.lastGeneral.value + 1; j++) {
      if (encodeSeqLength >
          currSeqLen[(nbChar - (input.length - endOfLoop)) * 14 + j]) {
        encodeSeqLength =
            currSeqLen[(nbChar - (input.length - endOfLoop)) * 14 + j];
        currentMode = j;
      }
    }
    if (currentMode > 6) {
      isShift = true;
    }
    if (isShift && tempSwitchMode[2 * currentMode + 1] < 14) {
      currentMode = tempSwitchMode[2 * currentMode + 1];
    }

    final encodeSeq = List<int>.filled(
      currSeqCounter + 1 + (isShift ? 1 : 0),
      0,
    );

    //check if byte mode is used more than 15 times in sequence
    //->>length will be increased by 13
    var counter = 0;
    var modeswitch = 0;
    encodeSeq[currSeqCounter] = currentMode; //prev_mode[(curr_seq_counter)*14+current_mode];//prev_mode[(curr_seq_counter+is_shift-1)*14+current_mode];
    for (var i = currSeqCounter; i > 0; i--) {
      if (encodeSeq[i] == 13 || encodeSeq[i] == 6) {
        counter++;
      } else {
        if (counter > 15) {
          encodeSeqLength += 13;

          //--------------------------------
          if (counter > 8207) //2^13+15
          {
            if (encodeSeq[i] == 0 ||
                encodeSeq[i] == 1 ||
                encodeSeq[i] == 7 ||
                encodeSeq[i] == 8) {
              modeswitch = 11;
            }
            if (encodeSeq[i] == 2 || encodeSeq[i] == 9) {
              modeswitch = 10;
            }
            if (encodeSeq[i] == 5 || encodeSeq[i] == 12) {
              modeswitch = 12;
            }
            final remainInByteMode = counter ~/ 8207;
            final remainInByteModeResidual = counter % 8207;
            encodeSeqLength += remainInByteMode * modeswitch;
            if (remainInByteModeResidual < 16) {
              encodeSeqLength += (remainInByteMode - 1) * 13;
            } else {
              encodeSeqLength += remainInByteMode * 13;
            }
            if (remainInByteModeResidual == 0) {
              encodeSeqLength -= modeswitch;
            }
          }
          //--------------------------------
          counter = 0;
        }
      }
      if (encodeSeq[i] < 14 && i - 1 != 0) {
        encodeSeq[i - 1] = prevMode[i * 14 + encodeSeq[i]];
        if (encodeSeq[i - 1] != encodeSeq[i]) {}
      } else if (i - 1 == 0) {
        encodeSeq[i - 1] = 0;
        if (encodeSeq[i - 1] != encodeSeq[i]) {}
        if (counter > 15) {
          encodeSeqLength += 13;

          //--------------------------------
          if (counter > 8207) //2^13+15
          {
            modeswitch = 11;
            final remainInByteMode = counter ~/ 8207;
            final remainInByteModeResidual = counter % 8207;
            encodeSeqLength += remainInByteMode * modeswitch;
            if (remainInByteModeResidual < 16) {
              encodeSeqLength += (remainInByteMode - 1) * 13;
            } else {
              encodeSeqLength += remainInByteMode * 13;
            }
            if (remainInByteModeResidual == 0) {
              encodeSeqLength -= modeswitch;
            }
          }
          //--------------------------------
          counter = 0;
        }
      } else {
        throw JabReturnException("Encoding sequence error");
      }
    }
    return (encodeSeq, encodeSeqLength);
  }

  JabDataBytes _encodeData(
    JabData data,
    int encodedLength,
    List<int> encodeSeq,
  ) {
    final encodedData = JabDataBytes(Uint8List(encodedLength));

    var counter = 0;
    var shiftBack = false;
    var position = 0;
    var currentEncodedLength = 0;
    var endOfLoop = data.length;
    var byteOffset = 0;
    var byteCounter = 0;
    var factor = 1;
    //encoding starts in upper case mode
    for (var i = 0; i < endOfLoop; i++) {
      var tmp = data.data[currentEncodedLength];
      if (tmp < 0) {
        tmp += 256;
      }
      if (position < encodedLength) {
        int decimalValue;
        //check if mode is switched
        if (encodeSeq[counter] != encodeSeq[counter + 1]) {
          //encode mode switch
          var length = latchShiftTo[encodeSeq[counter]][encodeSeq[counter + 1]];
          if (encodeSeq[counter + 1] == 6 || encodeSeq[counter + 1] == 13) {
            length -= 4;
          }
          if (length < encMax) {
            _convertDecToBin(
              modeSwitch[encodeSeq[counter]][encodeSeq[counter + 1]],
              encodedData.content,
              position,
              length,
            );
          } else {
            throw JabReturnException(
              "Encoding data failed. Mode switch from ${encodeSeq[counter]} to ${encodeSeq[counter + 1]} is not possible.",
            );
          }
          position += latchShiftTo[encodeSeq[counter]][encodeSeq[counter + 1]];
          if (encodeSeq[counter + 1] == 6 || encodeSeq[counter + 1] == 13) {
            position -= 4;
          }
          //check if latch or shift
          if ((encodeSeq[counter + 1] > 6 && encodeSeq[counter + 1] <= 13) ||
              (encodeSeq[counter + 1] == 13 && encodeSeq[counter + 2] != 13)) {
            shiftBack =
                true; //remember to shift back to mode from which was invoked
          }
        }
        //if not byte mode
        if (encodeSeq[counter + 1] % 7 != 6) // || end_of_loop-1 == i)
        {
          if (jabEncodingTable[tmp][encodeSeq[counter + 1] % 7] > -1 &&
              characterSize[encodeSeq[counter + 1] % 7] < encMax) {
            //encode character
            _convertDecToBin(
              jabEncodingTable[tmp][encodeSeq[counter + 1] % 7],
              encodedData.content,
              position,
              characterSize[encodeSeq[counter + 1] % 7],
            );
            position += characterSize[encodeSeq[counter + 1] % 7];
            counter++;
          } else if (jabEncodingTable[tmp][encodeSeq[counter + 1] % 7] < -1) {
            var tmp1 = data.data[currentEncodedLength + 1];
            if (tmp1 < 0) {
              tmp1 += 256;
            }
            //read next character to see if more efficient encoding possible
            if (((tmp == 44 || tmp == 46 || tmp == 58) && tmp1 == 32) ||
                (tmp == 13 && tmp1 == 10)) {
              decimalValue = jabEncodingTable[tmp][encodeSeq[counter + 1] % 7]
                  .abs();
            } else if (tmp == 13 && tmp1 != 10) {
              decimalValue = 18;
            } else {
              throw JabReturnException(
                "Encoding data failed. Character $tmp cannot be encoded in mode ${encodeSeq[counter + 1] % 7}.",
              );
            }
            if (characterSize[encodeSeq[counter + 1] % 7] < encMax) {
              _convertDecToBin(
                decimalValue,
                encodedData.content,
                position,
                characterSize[encodeSeq[counter + 1] % 7],
              );
            }
            position += characterSize[encodeSeq[counter + 1] % 7];
            counter++;
            endOfLoop--;
            currentEncodedLength++;
          } else {
            throw JabReturnException(
              "Encoding data failed. Character $tmp cannot be encoded in mode ${encodeSeq[counter + 1] % 7}.",
            );
          }
        } else {
          //byte mode
          if (encodeSeq[counter] != encodeSeq[counter + 1]) {
            //loop over sequence to check how many characters in byte mode follow
            byteCounter = 0;
            for (
              var byteLoop = counter + 1;
              byteLoop <= endOfLoop;
              byteLoop++
            ) {
              if (encodeSeq[byteLoop] == 6 || encodeSeq[byteLoop] == 13) {
                byteCounter++;
              } else {
                break;
              }
            }
            _convertDecToBin(
              byteCounter > 15 ? 0 : byteCounter,
              encodedData.content,
              position,
              4,
            );
            position += 4;
            if (byteCounter > 15) {
              if (byteCounter <= 8207) //8207=2^13+15; if number of bytes exceeds 8207, encoder shall shift to byte mode again from upper case mode && byte_counter < 8207
              {
                _convertDecToBin(
                  byteCounter - 15 - 1,
                  encodedData.content,
                  position,
                  13,
                );
              } else {
                _convertDecToBin(8191, encodedData.content, position, 13);
              }
              position += 13;
            }
            byteOffset = byteCounter;
          }
          if (byteOffset - byteCounter ==
              factor * 8207) //byte mode exceeds 2^13 + 15
          {
            if (encodeSeq[counter - (byteOffset - byteCounter)] == 0 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 7 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 1 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 8) {
              _convertDecToBin(
                124,
                encodedData.content,
                position,
                7,
              ); // shift from upper case to byte
              position += 7;
            }
            if (encodeSeq[counter - (byteOffset - byteCounter)] == 2 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 9) {
              _convertDecToBin(
                60,
                encodedData.content,
                position,
                5,
              ); // shift from numeric to byte
              position += 5;
            }
            if (encodeSeq[counter - (byteOffset - byteCounter)] == 5 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 12) {
              _convertDecToBin(
                252,
                encodedData.content,
                position,
                8,
              ); // shift from alphanumeric to byte
              position += 8;
            }
            _convertDecToBin(
              byteCounter > 15 ? 0 : byteCounter,
              encodedData.content,
              position,
              4,
            ); //write the first 4 bits
            position += 4;
            if (byteCounter > 15) //if more than 15 bytes -> use the next 13 bits to wirte the length
            {
              if (byteCounter <= 8207) //8207=2^13+15; if number of bytes exceeds 8207, encoder shall shift to byte mode again from upper case mode && byte_counter < 8207
              {
                _convertDecToBin(
                  byteCounter - 15 - 1,
                  encodedData.content,
                  position,
                  13,
                );
              } else //number exceeds 2^13 + 15
              {
                _convertDecToBin(8191, encodedData.content, position, 13);
              }
              position += 13;
            }
            factor++;
          }
          if (characterSize[encodeSeq[counter + 1] % 7] < encMax) {
            _convertDecToBin(
              tmp,
              encodedData.content,
              position,
              characterSize[encodeSeq[counter + 1] % 7],
            );
          } else {
            throw JabReturnException(
              "Encoding data failed. Character $tmp cannot be encoded in mode ${encodeSeq[counter + 1] % 7}.",
            );
          }
          position += characterSize[encodeSeq[counter + 1] % 7];
          counter++;
          byteCounter--;
        }
        //shift back to mode from which mode was invoked
        if (shiftBack && byteCounter == 0) {
          if (byteOffset == 0) {
            encodeSeq[counter] = encodeSeq[counter - 1];
          } else {
            encodeSeq[counter] = encodeSeq[counter - byteOffset];
          }
          shiftBack = false;
          byteOffset = 0;
        }
      } else {
        throw JabReturnException(
          "Encoding data failed. Encoded data length exceeds the maximum allowed length.",
        );
      }
      currentEncodedLength++;
    }
    return encodedData;
  }

  void _convertDecToBin(int dec, Uint8List bin, int startPosition, int length) {
    if (dec < 0) dec += 256;
    for (var j = 0; j < length; j++) {
      final t = dec % 2;
      bin[startPosition + length - 1 - j] = t;
      dec ~/= 2;
    }
  }

  void _setMasterSymbolVersion(JabData encodedData) {
    //calculate required number of data modules depending on data_length
    final netDataLength = encodedData.length;
    final payloadLength = netDataLength + 5; //plus S and flag bit
    if (symbolEccLevels[0] == 0) symbolEccLevels[0] = defaultEccLevel;
    symbols[0].wcwr[0] = ecclevel2wcwr[symbolEccLevels[0]][0];
    symbols[0].wcwr[1] = ecclevel2wcwr[symbolEccLevels[0]][1];

    //determine the minimum square symbol to fit data
    int? capacity;
    double netCapacity;
    var foundFlag = false;
    for (var i = 1; i <= 32; i++) {
      symbolVersions[0].x = i.toDouble();
      symbolVersions[0].y = i.toDouble();
      capacity = _getSymbolCapacity(0);
      netCapacity =
          (capacity / symbols[0].wcwr[1]) * symbols[0].wcwr[1] -
          (capacity / symbols[0].wcwr[1]) * symbols[0].wcwr[0];
      if (netCapacity >= payloadLength) {
        foundFlag = true;
        break;
      }
    }
    if (!foundFlag && capacity != null) {
      var level = -1;
      for (var j = symbolEccLevels[0] - 1; j > 0; j--) {
        netCapacity =
            (capacity / ecclevel2wcwr[j][1]) * ecclevel2wcwr[j][1] -
            (capacity / ecclevel2wcwr[j][1]) * ecclevel2wcwr[j][0];
        if (netCapacity >= payloadLength) {
          level = j;
        }
      }
      if (level > 0) {
        throw JabReturnException(
          "Message does not fit into one symbol with the given ECC level. Please use an ECC level lower than $level.",
        );
      } else {
        throw JabReturnException(
          "Message does not fit into one symbol. Use more symbols.",
        );
      }
    }
    //update symbol side size
    symbols[0].sideSize.x = versionToSize(symbolVersions[0].x);
    symbols[0].sideSize.y = versionToSize(symbolVersions[0].y);
  }

  int _getSymbolCapacity(int index) {
    //number of modules for finder patterns
    int nbModulesFp;
    if (index == 0) //master symbol
    {
      nbModulesFp = 4 * 17;
    } else //slave symbol
    {
      nbModulesFp = 4 * 7;
    }
    //number of modules for color palette
    final nbModulesPalette = colorNumber > 64
        ? (64 - 2) * colorPaletteNumber
        : (colorNumber - 2) * colorPaletteNumber;
    //number of modules for alignment pattern
    final sideSizeX = versionToSize(symbolVersions[index].x.toInt());
    final sideSizeY = versionToSize(symbolVersions[index].y.toInt());
    final numberOfApsX = jabApNum[(symbolVersions[index].x - 1).toInt()];
    final numberOfApsY = jabApNum[(symbolVersions[index].y - 1).toInt()];
    final nbModulesAp = (numberOfApsX * numberOfApsY - 4) * 7;
    //number of modules for metadata
    final nbOfBpm = math.log(colorNumber) ~/ math.log(2);
    var nbModulesMetadata = 0;
    if (index == 0) //master symbol
    {
      final nbMetadataBits = _getMetadataLength(index);
      if (nbMetadataBits > 0) {
        nbModulesMetadata =
            (nbMetadataBits - masterMetadataPart1Length) ~/
            nbOfBpm; //only modules for PartII
        if ((nbMetadataBits - masterMetadataPart1Length) % nbOfBpm != 0) {
          nbModulesMetadata++;
        }
        nbModulesMetadata +=
            masterMetadataPart1ModuleNumber; //add modules for PartI
      }
    }
    final capacity =
        (sideSizeX * sideSizeY -
            nbModulesFp -
            nbModulesAp -
            nbModulesPalette -
            nbModulesMetadata) *
        nbOfBpm;
    return capacity;
  }

  int _getMetadataLength(int index) {
    var length = 0;

    if (index == 0) //master symbol, the encoded length
    {
      //default mode, no metadata
      if (_isDefaultMode()) {
        length = 0;
      } else {
        //Part I
        length += masterMetadataPart1Length;
        //Part II
        length += masterMetadataPart2Length;
      }
    } else //slave symbol, the original net length
    {
      //Part I
      length += 2;
      //Part II
      final hostIndex = symbols[index].host;
      //V in Part II, compare symbol shape and size with host symbol
      if (symbolVersions[index].x != symbolVersions[hostIndex].x ||
          symbolVersions[index].y != symbolVersions[hostIndex].y) {
        length += 5;
      }
      //E in Part II
      if (symbolEccLevels[index] != symbolEccLevels[hostIndex]) {
        length += 6;
      }
    }
    return length;
  }

  bool _isDefaultMode() {
    return colorNumber == 8 &&
        (symbolEccLevels[0] == 0 || symbolEccLevels[0] == defaultEccLevel);
  }

  void _setSlaveMetadata() {
    //set slave metadata variables
    for (var i = 1; i < symbolNumber; i++) {
      var ss = 0;
      var se = 0;
      var v = 0;
      var e1 = 0;
      var e2 = 0;
      var metadataLength = 2; //Part I length
      //SS and V
      if (symbolVersions[i].x != symbolVersions[symbols[i].host].x) {
        ss = 1;
        v = symbolVersions[i].x.toInt() - 1;
        metadataLength += 5;
      } else if (symbolVersions[i].y != symbolVersions[symbols[i].host].y) {
        ss = 1;
        v = symbolVersions[i].y.toInt() - 1;
        metadataLength += 5;
      } else {
        ss = 0;
      }
      //SE and E
      if (symbolEccLevels[i] == 0 ||
          symbolEccLevels[i] == symbolEccLevels[symbols[i].host]) {
        se = 0;
      } else {
        se = 1;
        e1 = ecclevel2wcwr[symbolEccLevels[i]][0] - 3;
        e2 = ecclevel2wcwr[symbolEccLevels[i]][1] - 4;
        metadataLength += 6;
      }
      //write slave metadata
      symbols[i].metadata = JabDataBytes(Uint8List(metadataLength));
      //Part I
      symbols[i].metadata!.content[0] = ss;
      symbols[i].metadata!.content[1] = se;
      //Part II
      if (ss == 1) {
        _convertDecToBin(v, symbols[i].metadata!.content, 2, 5);
      }
      if (se == 1) {
        final startPos = (ss == 1) ? 7 : 2;
        _convertDecToBin(e1, symbols[i].metadata!.content, startPos, 3);
        _convertDecToBin(e2, symbols[i].metadata!.content, startPos + 3, 3);
      }
    }
  }

  void _fitDataIntoSymbols(JabDataBytes encodedData) {
    //calculate the net capacity of each symbol and the total net capacity
    final capacity = List<int>.filled(symbolNumber, 0);
    final netCapacity = List<int>.filled(symbolNumber, 0);
    var totalNetCapacity = 0;
    for (var i = 0; i < symbolNumber; i++) {
      capacity[i] = _getSymbolCapacity(i);
      symbols[i].wcwr[0] = ecclevel2wcwr[symbolEccLevels[i]][0];
      symbols[i].wcwr[1] = ecclevel2wcwr[symbolEccLevels[i]][1];
      netCapacity[i] =
          (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[1] -
          (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[0];
      totalNetCapacity += netCapacity[i];
    }
    //assign data into each symbol
    var assignedDataLength = 0;
    for (var i = 0; i < symbolNumber; i++) {
      //divide data proportionally
      var sDataLength = 0;
      if (i == symbolNumber - 1) {
        sDataLength = encodedData.length - assignedDataLength;
      } else {
        final prop = netCapacity[i] / totalNetCapacity;
        sDataLength = (prop * encodedData.length).toInt();
      }
      var sPayloadLength = sDataLength;

      //add flag bit
      sPayloadLength++;
      //add host metadata S length (master metadata Part III or slave metadata Part III)
      if (i == 0) {
        sPayloadLength += 4;
      } else {
        sPayloadLength += 3;
      }
      //add slave metadata length
      for (var j = 0; j < 4; j++) {
        if (symbols[i].slaves[j] > 0) {
          sPayloadLength += symbols[symbols[i].slaves[j]].metadata!.length;
        }
      }

      //check if the full payload exceeds net capacity
      if (sPayloadLength > netCapacity[i]) {
        throw JabReturnException(
          "Message does not fit into the specified code. Use higher symbol version.",
        );
      }

      //add metadata E for slave symbols if free capacity available
      var j = 0;
      while (netCapacity[i] - sPayloadLength >= 6 && j < 4) {
        if (symbols[i].slaves[j] > 0) {
          if (symbols[symbols[i].slaves[j]].metadata!.data[1] == 0) //check SE
          {
            _addE2SlaveMetadata(symbols[symbols[i].slaves[j]]);
            sPayloadLength += 6; //add E length
          }
        }
        j++;
      }

      //get optimal code rate
      var pnLength = sPayloadLength;
      if (i == 0) {
        if (!_isDefaultMode()) {
          _getOptimalECC(capacity[i], sPayloadLength, symbols[i].wcwr);
          pnLength =
              (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[1] -
              (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[0];
        } else {
          pnLength = netCapacity[i];
        }
      } else {
        if (symbols[i].metadata!.data[1] == 1) //SE = 1
        {
          _getOptimalECC(capacity[i], pnLength, symbols[i].wcwr);
          pnLength =
              (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[1] -
              (capacity[i] ~/ symbols[i].wcwr[1]) * symbols[i].wcwr[0];
          _updateSlaveMetadataE(symbols[i].host, i);
        } else {
          pnLength = netCapacity[i];
        }
      }

      //start to set full payload
      symbols[i].data = JabDataBytes(Uint8List(pnLength));
      //set data
      for (var k = 0; k < sDataLength; k++) {
        symbols[i].data!.content[k] =
            encodedData.content[assignedDataLength + k];
      }
      assignedDataLength += sDataLength;
      //set flag bit
      var setPos = sPayloadLength - 1;
      symbols[i].data!.content[setPos--] = 1;
      //set host metadata S
      for (var k = 0; k < 4; k++) {
        if (symbols[i].slaves[k] > 0) {
          symbols[i].data!.content[setPos--] = 1;
        } else if (symbols[i].slaves[k] == 0) {
          symbols[i].data!.content[setPos--] = 0;
        }
      }
      //set slave metadata
      for (var k = 0; k < 4; k++) {
        if (symbols[i].slaves[k] > 0) {
          for (
            var m = 0;
            m < symbols[symbols[i].slaves[k]].metadata!.length;
            m++
          ) {
            symbols[i].data!.content[setPos--] =
                symbols[symbols[i].slaves[k]].metadata!.data[m];
          }
        }
      }
    }
  }

  void _addE2SlaveMetadata(JabSymbol slave) {
    //copy old metadata to new metadata
    final oldMetadataLength = slave.metadata!.length;
    final newMetadataLength = oldMetadataLength + 6;
    final oldMetadata = slave.metadata;
    slave.metadata = JabDataBytes(Uint8List(newMetadataLength));
    for (var i = 0; i < oldMetadataLength; i++) {
      slave.metadata!.content[i] = oldMetadata!.content[i];
    }

    //update SE = 1
    slave.metadata!.content[1] = 1;
    //set variable E
    final e1 = slave.wcwr[0] - 3;
    final e2 = slave.wcwr[1] - 4;
    _convertDecToBin(e1, slave.metadata!.content, oldMetadataLength, 3);
    _convertDecToBin(e2, slave.metadata!.content, oldMetadataLength + 3, 3);
  }

  void _getOptimalECC(int capacity, int netDataLength, List<int> wcwr) {
    var min = capacity;
    for (var k = 3; k <= 6 + 2; k++) {
      for (var j = k + 1; j <= 6 + 3; j++) {
        final dist =
            (capacity ~/ j) * j -
            (capacity ~/ j) * k -
            netDataLength; //max_gross_payload = floor(capacity / wr) * wr
        if (dist < min && dist >= 0) {
          wcwr[1] = j;
          wcwr[0] = k;
          min = dist;
        }
      }
    }
  }

  void _updateSlaveMetadataE(int hostIndex, int slaveIndex) {
    final host = symbols[hostIndex];
    final slave = symbols[slaveIndex];

    var offset = host.data!.length - 1;
    //find the start flag of metadata
    final hostDataContent = host.data!.data;
    while (hostDataContent[offset] == 0) {
      offset--;
    }
    //skip the flag bit
    offset--;
    //skip host metadata S
    if (hostIndex == 0) {
      offset -= 4;
    } else {
      offset -= 3;
    }
    //skip other slave symbol's metadata
    for (var i = 0; i < 4; i++) {
      if (host.slaves[i] == slaveIndex) {
        break;
      } else if (host.slaves[i] <= 0) {
        continue;
      } else {
        offset -= symbols[host.slaves[i]].metadata!.length;
      }
    }
    //skip SS, SE and possibly V
    if (slave.metadata!.data[0] == 1) {
      offset -= 7;
    } else {
      offset -= 2;
    }
    //update E
    final e = Uint8List(6);
    final e1 = slave.wcwr[0] - 3;
    final e2 = slave.wcwr[1] - 4;
    _convertDecToBin(e1, e, 0, 3);
    _convertDecToBin(e2, e, 3, 3);
    for (var i = 0; i < 6; i++) {
      host.data!.content[offset--] = e[i];
    }
  }

  void _encodeMasterMetadata() {
    final partILength = masterMetadataPart1Length ~/ 2; //partI net length
    final partIILength = masterMetadataPart2Length ~/ 2; //partII net length
    final vLength = 10;
    final eLength = 6;
    final mskLength = 3;
    //set master metadata variables
    final nc = math.log(colorNumber) ~/ math.log(2.0) - 1;
    final v =
        ((symbolVersions[0].x.toInt() - 1) << 5) +
        (symbolVersions[0].y.toInt() - 1);
    final e1 = symbols[0].wcwr[0] - 3;
    final e2 = symbols[0].wcwr[1] - 4;
    final msk = defaultMaskingReference;

    //write each part of master metadata
    //Part I
    final partI = JabDataBytes(Uint8List(partILength));
    _convertDecToBin(nc, partI.content, 0, partI.length);
    //Part II
    final partII = JabDataBytes(Uint8List(partIILength));
    _convertDecToBin(v, partII.content, 0, vLength);
    _convertDecToBin(e1, partII.content, vLength, 3);
    _convertDecToBin(e2, partII.content, vLength + 3, 3);
    _convertDecToBin(msk, partII.content, vLength + eLength, mskLength);

    //encode each part of master metadata
    final wcwr = <int>[2, -1];
    //Part I
    final encodedPartI = _encodeLDPC(partI, wcwr);
    //Part II
    final encodedPartII = _encodeLDPC(partII, wcwr);

    final encodedMetadataLength = encodedPartI.length + encodedPartII.length;
    symbols[0].metadata = JabDataBytes(Uint8List(encodedMetadataLength));
    //copy encoded parts into metadata
    symbols[0].metadata!.content.setRange(
      0,
      encodedPartI.length,
      encodedPartI.content,
    );
    symbols[0].metadata!.content.setRange(
      encodedPartI.length,
      encodedPartI.length + encodedPartII.length,
      encodedPartII.content,
    );
  }

  JabDataBytes _encodeLDPC(JabDataBytes data, List<int> coderateParams) {
    var matrixRank = 0;
    int wc;
    int wr;
    int pg;
    int pn; //number of '1' in column //number of '1' in row //gross message length //number of parity check symbols //calculate required parameters
    wc = coderateParams[0];
    wr = coderateParams[1];
    pn = data.length;
    if (wr > 0) {
      pg = ((pn * wr) / (wr - wc)).ceil();
      pg = wr * (pg / wr).ceil();
    } else {
      pg = pn * 2;
    }

    developer.debugger(
      when: fTestMode,
      message: "wc: $wc, wr: $wr\tPg: $pg, Pn: $pn",
    );

    //in order to speed up the ldpc encoding, sub blocks are established
    var nbSubBlocks = 0;
    for (var i = 1; i < 10000; i++) {
      if (pg / i < 2700) {
        nbSubBlocks = i;
        break;
      }
    }
    var pgSubBlock = 0;
    var pnSubBlock = 0;
    if (wr > 0) {
      pgSubBlock = ((pg / nbSubBlocks) ~/ wr) * wr;
      pnSubBlock = pgSubBlock * (wr - wc) ~/ wr;
    } else {
      pgSubBlock = pg;
      pnSubBlock = pn;
    }
    var encodingIterations = nbSubBlocks = pg ~/ pgSubBlock; //nb_sub_blocks;
    if (pnSubBlock * nbSubBlocks < pn) {
      encodingIterations--;
    }
    List<int> matrixA;
    //Matrix A
    if (wr > 0) {
      matrixA = _createMatrixA(wc, wr, pgSubBlock);
    } else {
      matrixA = _createMetadataMatrixA(wc, pgSubBlock);
    }
    final encode = true;
    gaussJordan(
      matrixA,
      wc,
      wr,
      pgSubBlock,
      matrixRank,
      (r) => matrixRank = r,
      encode,
    );
    //Generator Matrix
    var g = createGeneratorMatrix(matrixA, pgSubBlock, pgSubBlock - matrixRank);

    final eccEncodedData = JabDataBytes(Uint8List(pg));
    final dataContent = data.content;

    int temp;
    int loop;
    var offset = ((pgSubBlock - matrixRank) / 32).ceil();
    //G * message = ecc_encoded_Data
    for (var iter = 0; iter < encodingIterations; iter++) {
      for (var i = 0; i < pgSubBlock; i++) {
        temp = 0;
        loop = 0;
        final offsetIndex = offset * i;
        for (var j = iter * pnSubBlock; j < (iter + 1) * pnSubBlock; j++) {
          temp ^=
              (((g[offsetIndex + loop ~/ 32] >> (31 - loop % 32)) & 1) &
                  ((dataContent[j] >> 0) & 1)) <<
              0;
          loop++;
        }
        eccEncodedData.content[i + iter * pgSubBlock] = (temp >> 0) & 1;
      }
    }
    if (encodingIterations != nbSubBlocks) {
      final start = encodingIterations * pnSubBlock;
      final lastIndex = encodingIterations * pgSubBlock;
      matrixRank = 0;
      pgSubBlock = pg - encodingIterations * pgSubBlock;
      pnSubBlock = pgSubBlock * (wr - wc) ~/ wr;
      final matrixA = _createMatrixA(wc, wr, pgSubBlock);
      gaussJordan(
        matrixA,
        wc,
        wr,
        pgSubBlock,
        matrixRank,
        (r) => matrixRank = r,
        encode,
      );
      g = createGeneratorMatrix(matrixA, pgSubBlock, pgSubBlock - matrixRank);
      offset = ((pgSubBlock - matrixRank) / 32).ceil();
      for (var i = 0; i < pgSubBlock; i++) {
        temp = 0;
        loop = 0;
        final offsetIndex = offset * i;
        for (var j = start; j < data.length; j++) {
          temp ^=
              (((g[offsetIndex + loop ~/ 32] >> (31 - loop % 32)) & 1) &
                  ((dataContent[j] >> 0) & 1)) <<
              0;
          loop++;
        }
        eccEncodedData.content[i + lastIndex] = (temp >> 0) & 1;
      }
    }
    return eccEncodedData;
  }

  List<int> _createMatrixA(int wc, int wr, int capacity) {
    int nbPcb;
    if (wr < 4) {
      nbPcb = capacity ~/ 2;
    } else {
      nbPcb = capacity ~/ wr * wc;
    }

    final effwidth = (capacity / 32).ceil() * 32;
    final offset = (capacity / 32).ceil();
    //create a matrix with '0' entries
    final matrixA = Uint32List((capacity / 32).ceil() * nbPcb);
    final permutation = Uint32List(capacity);
    for (var i = 0; i < capacity; i++) {
      permutation[i] = i;
    }

    //Fill the first set with consecutive ones in each row
    for (var i = 0; i < capacity ~/ wr; i++) {
      for (var j = 0; j < wr; j++) {
        matrixA[(i * (effwidth + wr) + j) ~/ 32] |=
            1 << (31 - ((i * (effwidth + wr) + j) % 32));
      }
    }
    //Permutate the columns and fill the remaining matrix
    //generate matrixA by following Gallagers algorithm
    setSeed(lpdcMessageSeed);
    for (var i = 1; i < wc; i++) {
      final offIndex = i * (capacity ~/ wr);
      for (var j = 0; j < capacity; j++) {
        final pos = (lcg64Temper() / uint32Max * (capacity - j)).toInt();
        for (var k = 0; k < capacity ~/ wr; k++) {
          matrixA[(offIndex + k) * offset + j ~/ 32] |=
              ((matrixA[(permutation[pos] ~/ 32 + k * offset)] >>
                      (31 - permutation[pos] % 32)) &
                  1) <<
              (31 - j % 32);
        }
        final tmp = permutation[capacity - 1 - j];
        permutation[capacity - 1 - j] = permutation[pos];
        permutation[pos] = tmp;
      }
    }
    return matrixA;
  }

  List<int> _createMetadataMatrixA(int wc, int capacity) {
    final nbPcb = capacity ~/ 2;
    final offset = (capacity / 32).ceil();
    //create a matrix with '0' entries
    final matrixA = Uint32List(offset * nbPcb);
    final permutation = Uint32List(capacity);
    for (var i = 0; i < capacity; i++) {
      permutation[i] = i;
    }
    setSeed(lpdcMetadataSeed);
    var nbOnce = capacity * nbPcb ~/ wc + 3;
    nbOnce = nbOnce ~/ nbPcb;
    //Fill matrix randomly
    for (var i = 0; i < nbPcb; i++) {
      for (var j = 0; j < nbOnce; j++) {
        final pos = (lcg64Temper() / uint32Max * (capacity - j)).toInt();
        matrixA[i * offset + permutation[pos] ~/ 32] |=
            1 << (31 - permutation[pos] % 32);
        final tmp = permutation[capacity - 1 - j];
        permutation[capacity - 1 - j] = permutation[pos];
        permutation[pos] = tmp;
      }
    }
    return matrixA;
  }

  // masterPalettePlacementIndex only defines 8 columns (colors 0-7); for
  // colorNumber > 8 the same permutation is repeated for each block of 8 colors.
  int _masterPaletteColorAt(int row, int i, int colorNumber) {
    final block = i ~/ 8;
    final base = masterPalettePlacementIndex[row][i % 8];
    return (base + block * 8) % colorNumber;
  }

  int _slavePaletteColorAt(int i, int colorNumber) {
    final block = i ~/ 8;
    final base = slavePalettePlacementIndex[i % 8];
    return (base + block * 8) % colorNumber;
  }

  void _createMatrix(int index, JabData eccEncodedData) {
    //Allocate matrix
    symbols[index].matrix = List<int>.filled(
      (symbols[index].sideSize.x * symbols[index].sideSize.y).toInt(),
      0,
    );
    //Allocate boolean matrix
    symbols[index].dataMap = List<int>.filled(
      (symbols[index].sideSize.x * symbols[index].sideSize.y).toInt(),
      1,
    );

    //set alignment patterns
    final nc = math.log(colorNumber) ~/ math.log(2.0) - 1;
    final apxCoreColor = apxCoreColorIndex[nc];
    final apxPeriColor = apnCoreColorIndex[nc];
    final sideVerXIndex = sizeToVersion(symbols[index].sideSize.x.toInt()) - 1;
    final sideVerYIndex = sizeToVersion(symbols[index].sideSize.y.toInt()) - 1;
    for (var x = 0; x < jabApNum[sideVerXIndex]; x++) {
      int left;
      if (x.isOdd) {
        left = 0;
      } else {
        left = 1;
      }
      for (var y = 0; y < jabApNum[sideVerYIndex]; y++) {
        int xOffset = jabApPos[sideVerXIndex][x] - 1;
        int yOffset = jabApPos[sideVerYIndex][y] - 1;
        //left alignment patterns
        if (left == 1 &&
            (x != 0 || y != 0) &&
            (x != 0 || y != jabApNum[sideVerYIndex] - 1) &&
            (x != jabApNum[sideVerXIndex] - 1 || y != 0) &&
            (x != jabApNum[sideVerXIndex] - 1 ||
                y != jabApNum[sideVerYIndex] - 1)) {
          symbols[index].matrix![(yOffset - 1) *
                      symbols[index].sideSize.x.toInt() +
                  xOffset -
                  1] =
              symbols[index].matrix![(yOffset - 1) * symbols[index].sideSize.x.toInt() +
                      xOffset] =
                  symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() + xOffset - 1] = symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() + xOffset + 1] = symbols[index].matrix![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].matrix![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset + 1] = apxPeriColor;
          symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() +
                  xOffset] =
              apxCoreColor;

          symbols[index].dataMap![(yOffset - 1) *
                      symbols[index].sideSize.x.toInt() +
                  xOffset -
                  1] =
              symbols[index].dataMap![(yOffset - 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset - 1] = symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset + 1] = symbols[index].dataMap![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].dataMap![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset + 1] =
                  symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset] = 0;
        }
        //right alignment patterns
        else if (left == 0 &&
            (x != 0 || y != 0) &&
            (x != 0 || y != jabApNum[sideVerYIndex] - 1) &&
            (x != jabApNum[sideVerXIndex] - 1 || y != 0) &&
            (x != jabApNum[sideVerXIndex] - 1 ||
                y != jabApNum[sideVerYIndex] - 1)) {
          symbols[index].matrix![(yOffset - 1) *
                      symbols[index].sideSize.x.toInt() +
                  xOffset +
                  1] =
              symbols[index].matrix![(yOffset - 1) * symbols[index].sideSize.x.toInt() +
                      xOffset] =
                  symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() + xOffset - 1] = symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() + xOffset + 1] = symbols[index].matrix![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].matrix![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset - 1] = apxPeriColor;
          symbols[index].matrix![yOffset * symbols[index].sideSize.x.toInt() +
                  xOffset] =
              apxCoreColor;

          symbols[index].dataMap![(yOffset - 1) *
                      symbols[index].sideSize.x.toInt() +
                  xOffset +
                  1] =
              symbols[index].dataMap![(yOffset - 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset - 1] = symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset + 1] = symbols[index].dataMap![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset] = symbols[index].dataMap![(yOffset + 1) * symbols[index].sideSize.x.toInt() + xOffset - 1] =
                  symbols[index].dataMap![yOffset * symbols[index].sideSize.x.toInt() + xOffset] = 0;
        }
        if (left == 0) {
          left = 1;
        } else {
          left = 0;
        }
      }
    }

    //outer layers of finder pattern for master symbol
    if (index == 0) {
      //if k=0 center, k=1 first layer, k=2 second layer
      for (var k = 0; k < 3; k++) {
        for (var i = 0; i < k + 1; i++) {
          for (var j = 0; j < k + 1; j++) {
            if (i == k || j == k) {
              final fp0ColorIndex = k.isOdd
                  ? fp3CoreColorIndex[nc]
                  : fp0CoreColorIndex[nc];
              final fp1ColorIndex = k.isOdd
                  ? fp2CoreColorIndex[nc]
                  : fp1CoreColorIndex[nc];
              final fp2ColorIndex = k.isOdd
                  ? fp1CoreColorIndex[nc]
                  : fp2CoreColorIndex[nc];
              final fp3ColorIndex = k.isOdd
                  ? fp0CoreColorIndex[nc]
                  : fp3CoreColorIndex[nc];

              //upper pattern
              symbols[index].matrix![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].matrix![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      fp0ColorIndex;
              symbols[index].dataMap![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].dataMap![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      0;

              symbols[index].matrix![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].matrix![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      fp1ColorIndex;
              symbols[index].dataMap![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].dataMap![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      0;

              //lower pattern
              symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      fp2ColorIndex;
              symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      0;

              symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      fp3ColorIndex;
              symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      0;
            }
          }
        }
      }
    } else //finder alignments in slave
    {
      //if k=0 center, k=1 first layer
      for (var k = 0; k < 2; k++) {
        for (var i = 0; i < k + 1; i++) {
          for (var j = 0; j < k + 1; j++) {
            if (i == k || j == k) {
              int ap0ColorIndex;
              int ap1ColorIndex;
              int ap2ColorIndex;
              int ap3ColorIndex;
              ap0ColorIndex = ap1ColorIndex = ap2ColorIndex = ap3ColorIndex =
                  k.isOdd ? apxCoreColorIndex[nc] : apnCoreColorIndex[nc];
              //upper pattern
              symbols[index].matrix![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].matrix![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      ap0ColorIndex;
              symbols[index].dataMap![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].dataMap![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      0;

              symbols[index].matrix![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].matrix![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      ap1ColorIndex;
              symbols[index].dataMap![(distanceToBorder - (i + 1)) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].dataMap![(distanceToBorder + (i - 1)) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      0;

              //lower pattern
              symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      ap2ColorIndex;
              symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      symbols[index].sideSize.x.toInt() -
                      (distanceToBorder - 1) -
                      j -
                      1] =
                  symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          symbols[index].sideSize.x.toInt() -
                          (distanceToBorder - 1) +
                          j -
                          1] =
                      0;

              symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].matrix![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      ap3ColorIndex;
              symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                              distanceToBorder +
                              i) *
                          symbols[index].sideSize.x.toInt() +
                      distanceToBorder -
                      j -
                      1] =
                  symbols[index].dataMap![(symbols[index].sideSize.y.toInt() -
                                  distanceToBorder -
                                  i) *
                              symbols[index].sideSize.x.toInt() +
                          distanceToBorder +
                          j -
                          1] =
                      0;
            }
          }
        }
      }
    }

    //Metadata and color palette placement
    final nbOfBitsPerMod = math.log(colorNumber) ~/ math.log(2);
    int colorIndex;
    var moduleCount = 0;
    int x;
    int y;

    //get color index for color palette
    final paletteIndexSize = colorNumber > 64 ? 64 : colorNumber;
    final paletteIndex = List<int>.filled(paletteIndexSize, 0);
    getColorPaletteIndex(paletteIndex, paletteIndexSize, colorNumber);

    if (index == 0) //place metadata and color palette in master symbol
    {
      x = masterMetadataX;
      y = masterMetadataY;
      var metadataIndex = 0;
      //metadata Part I
      if (!_isDefaultMode()) {
        while (metadataIndex < symbols[index].metadata!.length &&
            metadataIndex < masterMetadataPart1Length) {
          //Read 3 bits from encoded PartI each time
          final bit1 = symbols[index].metadata!.data[metadataIndex + 0];
          final bit2 = symbols[index].metadata!.data[metadataIndex + 1];
          final bit3 = symbols[index].metadata!.data[metadataIndex + 2];
          final val = (bit1 << 2) + (bit2 << 1) + bit3;
          //place two modules according to the value of every 3 bits
          for (var i = 0; i < 2; i++) {
            colorIndex = ncColorEncodeTable[val][i] % colorNumber;
            symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
                colorIndex;
            symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] =
                0;
            moduleCount++;
            getNextMetadataModuleInMaster(
              symbols[index].sideSize.y.toInt(),
              symbols[index].sideSize.x.toInt(),
              moduleCount,
              () => x,
              (t) => x = t,
              () => y,
              (t) => y = t,
            );
          }
          metadataIndex += 3;
        }
      }
      //color palette
      for (
        var i = 2;
        i < math.min(colorNumber, 64);
        i++
      ) //skip the first two colors in finder pattern
      {
        symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
            paletteIndex[_masterPaletteColorAt(0, i, colorNumber)];
        symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] = 0;
        moduleCount++;
        getNextMetadataModuleInMaster(
          symbols[index].sideSize.y.toInt(),
          symbols[index].sideSize.x.toInt(),
          moduleCount,
          () => x,
          (t) => x = t,
          () => y,
          (t) => y = t,
        );

        symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
            paletteIndex[_masterPaletteColorAt(1, i, colorNumber)];
        symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] = 0;
        moduleCount++;
        getNextMetadataModuleInMaster(
          symbols[index].sideSize.y.toInt(),
          symbols[index].sideSize.x.toInt(),
          moduleCount,
          () => x,
          (t) => x = t,
          () => y,
          (t) => y = t,
        );

        symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
            paletteIndex[_masterPaletteColorAt(2, i, colorNumber)];
        symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] = 0;
        moduleCount++;
        getNextMetadataModuleInMaster(
          symbols[index].sideSize.y.toInt(),
          symbols[index].sideSize.x.toInt(),
          moduleCount,
          () => x,
          (t) => x = t,
          () => y,
          (t) => y = t,
        );

        symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
            paletteIndex[_masterPaletteColorAt(3, i, colorNumber)];
        symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] = 0;
        moduleCount++;
        getNextMetadataModuleInMaster(
          symbols[index].sideSize.y.toInt(),
          symbols[index].sideSize.x.toInt(),
          moduleCount,
          () => x,
          (t) => x = t,
          () => y,
          (t) => y = t,
        );
      }
      //metadata PartII
      if (!_isDefaultMode()) {
        while (metadataIndex < symbols[index].metadata!.length) {
          colorIndex = 0;
          for (var j = 0; j < nbOfBitsPerMod; j++) {
            if (metadataIndex < symbols[index].metadata!.length) {
              colorIndex +=
                  (symbols[index].metadata!.data[metadataIndex]) <<
                  (nbOfBitsPerMod - 1 - j);
              metadataIndex++;
            } else {
              break;
            }
          }
          symbols[index].matrix![y * symbols[index].sideSize.x.toInt() + x] =
              colorIndex;
          symbols[index].dataMap![y * symbols[index].sideSize.x.toInt() + x] =
              0;
          moduleCount++;
          getNextMetadataModuleInMaster(
            symbols[index].sideSize.y.toInt(),
            symbols[index].sideSize.x.toInt(),
            moduleCount,
            () => x,
            (t) => x = t,
            () => y,
            (t) => y = t,
          );
        }
      }
    } else //place color palette in slave symbol
    {
      //color palette
      final width = symbols[index].sideSize.x.toInt();
      final height = symbols[index].sideSize.y.toInt();
      // slavePalettePosition only has 32 fixed slots, so cap the loop there.
      final slavePaletteLimit = math.min(
        math.min(colorNumber, 64),
        slavePalettePosition.length + 2,
      );
      for (
        var i = 2;
        i < slavePaletteLimit;
        i++
      ) //skip the first two colors in alignment pattern
      {
        final slaveColorIndex =
            paletteIndex[_slavePaletteColorAt(i, colorNumber)];
        //left
        symbols[index].matrix![slavePalettePosition[i - 2].y.toInt() * width +
                slavePalettePosition[i - 2].x.toInt()] =
            slaveColorIndex;
        symbols[index].dataMap![slavePalettePosition[i - 2].y.toInt() * width +
                slavePalettePosition[i - 2].x.toInt()] =
            0;
        //top
        symbols[index].matrix![slavePalettePosition[i - 2].x.toInt() * width +
                (width - 1 - slavePalettePosition[i - 2].y.toInt())] =
            slaveColorIndex;
        symbols[index].dataMap![slavePalettePosition[i - 2].x.toInt() * width +
                (width - 1 - slavePalettePosition[i - 2].y.toInt())] =
            0;
        //right
        symbols[index].matrix![(height -
                        1 -
                        slavePalettePosition[i - 2].y.toInt()) *
                    width +
                (width - 1 - slavePalettePosition[i - 2].x.toInt())] =
            slaveColorIndex;
        symbols[index].dataMap![(height -
                        1 -
                        slavePalettePosition[i - 2].y.toInt()) *
                    width +
                (width - 1 - slavePalettePosition[i - 2].x.toInt())] =
            0;
        //bottom
        symbols[index].matrix![(height -
                        1 -
                        slavePalettePosition[i - 2].x.toInt()) *
                    width +
                slavePalettePosition[i - 2].y.toInt()] =
            slaveColorIndex;
        symbols[index].dataMap![(height -
                        1 -
                        slavePalettePosition[i - 2].x.toInt()) *
                    width +
                slavePalettePosition[i - 2].y.toInt()] =
            0;
      }
    }
    //Data placement
    var writtenMessPart = 0;
    var padding = 0;
    final eccEncodedContent = eccEncodedData.data;
    for (var startI = 0; startI < symbols[index].sideSize.x; startI++) {
      for (
        var i = startI;
        i < symbols[index].sideSize.x * symbols[index].sideSize.y;
        i = i + symbols[index].sideSize.x.toInt()
      ) {
        if (symbols[index].dataMap![i] != 0 &&
            writtenMessPart < eccEncodedData.length) {
          colorIndex = 0;
          for (var j = 0; j < nbOfBitsPerMod; j++) {
            if (writtenMessPart < eccEncodedData.length) {
              colorIndex +=
                  (eccEncodedContent[writtenMessPart]) <<
                  (nbOfBitsPerMod - 1 - j); //*pow(2,nb_of_bits_per_mod-1-j);
            } else {
              colorIndex +=
                  padding <<
                  (nbOfBitsPerMod - 1 - j); //*pow(2,nb_of_bits_per_mod-1-j);
              if (padding == 0) {
                padding = 1;
              } else {
                padding = 0;
              }
            }
            writtenMessPart++;
          }
          symbols[index].matrix![i] = colorIndex; //i % color_number;
        } else if (symbols[index].dataMap![i] != 0) //write padding bits
        {
          colorIndex = 0;
          for (var j = 0; j < nbOfBitsPerMod; j++) {
            colorIndex +=
                padding <<
                (nbOfBitsPerMod - 1 - j); //*pow(2,nb_of_bits_per_mod-1-j);
            if (padding == 0) {
              padding = 1;
            } else {
              padding = 0;
            }
          }
          symbols[index].matrix![i] = colorIndex; //i % color_number;
        }
      }
    }
  }

  _JabCode _getCodePara() {
    final cp = _JabCode();
    //calculate the module size in pixel
    if (masterSymbolWidth != 0 || masterSymbolHeight != 0) {
      final dimensionX = masterSymbolWidth ~/ symbols[0].sideSize.x;
      final dimensionY = masterSymbolHeight ~/ symbols[0].sideSize.y;
      cp.dimension = dimensionX > dimensionY ? dimensionX : dimensionY;
      if (cp.dimension! < 1) {
        cp.dimension = 1;
      }
    } else {
      cp.dimension = moduleSize;
    }

    //find the coordinate range of symbols
    cp
      ..minX = 0
      ..minY = 0;
    var maxX = 0;
    var maxY = 0;
    for (var i = 0; i < symbolNumber; i++) {
      //find the mininal x and y
      if (jabSymbolPos[symbolPositions[i]].x < cp.minX!) {
        cp.minX = jabSymbolPos[symbolPositions[i]].x.toInt();
      }
      if (jabSymbolPos[symbolPositions[i]].y < cp.minY!) {
        cp.minY = jabSymbolPos[symbolPositions[i]].y.toInt();
      }
      //find the maximal x and y
      if (jabSymbolPos[symbolPositions[i]].x > maxX) {
        maxX = jabSymbolPos[symbolPositions[i]].x.toInt();
      }
      if (jabSymbolPos[symbolPositions[i]].y > maxY) {
        maxY = jabSymbolPos[symbolPositions[i]].y.toInt();
      }
    }

    //calculate the code size
    cp.rows = maxY - cp.minY! + 1;
    cp.cols = maxX - cp.minX! + 1;
    cp.rowHeight = List<int>.filled(cp.rows!, 0);
    cp.colWidth = List<int>.filled(cp.cols!, 0);
    cp.codeSize = Vector2.zero();
    var flag = false;
    for (var x = cp.minX!; x <= maxX; x++) {
      flag = false;
      for (var i = 0; i < symbolNumber; i++) {
        if (jabSymbolPos[symbolPositions[i]].x == x) {
          cp.colWidth![x - cp.minX!] = symbols[i].sideSize.x.toInt();
          cp.codeSize!.x += cp.colWidth![x - cp.minX!];
          flag = true;
        }
        if (flag) break;
      }
    }
    for (var y = cp.minY!; y <= maxY; y++) {
      flag = false;
      for (var i = 0; i < symbolNumber; i++) {
        if (jabSymbolPos[symbolPositions[i]].y == y) {
          cp.rowHeight![y - cp.minY!] = symbols[i].sideSize.y.toInt();
          cp.codeSize!.y += cp.rowHeight![y - cp.minY!];
          flag = true;
        }
        if (flag) break;
      }
    }
    return cp;
  }

  void _maskSymbols(int maskType, List<int>? masked, _JabCode? cp) {
    for (var k = 0; k < symbolNumber; k++) {
      var startx = 0;
      var starty = 0;
      if (masked != null && cp != null) {
        //calculate the starting coordinates of the symbol matrix
        int col = jabSymbolPos[symbolPositions[k]].x.toInt() - cp.minX!;
        int row = jabSymbolPos[symbolPositions[k]].y.toInt() - cp.minY!;
        for (var c = 0; c < col; c++) {
          startx += cp.colWidth![c];
        }
        for (var r = 0; r < row; r++) {
          starty += cp.rowHeight![r];
        }
      }
      int symbolWidth = symbols[k].sideSize.x.toInt();
      int symbolHeight = symbols[k].sideSize.y.toInt();

      //apply mask on the symbol
      for (var y = 0; y < symbolHeight; y++) {
        for (var x = 0; x < symbolWidth; x++) {
          var index = symbols[k].matrix![y * symbolWidth + x];
          if (symbols[k].dataMap![y * symbolWidth + x] != 0) {
            switch (maskType) {
              case 0:
                index ^= (x + y) % colorNumber;
              case 1:
                index ^= x % colorNumber;
              case 2:
                index ^= y % colorNumber;
              case 3:
                index ^= (x ~/ 2 + y ~/ 3) % colorNumber;
              case 4:
                index ^= (x ~/ 3 + y ~/ 2) % colorNumber;
              case 5:
                index ^= ((x + y) ~/ 2 + (x + y) ~/ 3) % colorNumber;
              case 6:
                index ^=
                    ((x * x * y) % 7 + (2 * x * x + 2 * y) % 19) % colorNumber;
              case 7:
                index ^= ((x * y * y) % 5 + (2 * x + y * y) % 13) % colorNumber;
            }
            if (masked != null && cp != null) {
              masked[(y + starty) * cp.codeSize!.x.toInt() + (x + startx)] =
                  index;
            } else {
              symbols[k].matrix![y * symbolWidth + x] = index;
            }
          } else {
            if (masked != null && cp != null) {
              masked[(y + starty) * cp.codeSize!.x.toInt() + (x + startx)] =
                  index; //copy non-data module
            }
          }
        }
      }
    }
  }

  int _maskCode(_JabCode cp) {
    var maskType = 0;
    var minPenaltyScore = 10000;

    //allocate memory for masked code
    final masked = List<int>.filled(
      cp.codeSize!.x.toInt() * cp.codeSize!.y.toInt(),
      -1,
    );

    //evaluate each mask pattern
    for (var t = 0; t < numberOfMaskPatterns; t++) {
      var penaltyScore = 0;
      _maskSymbols(t, masked, cp);
      //calculate the penalty score
      penaltyScore = evaluateMask(
        masked,
        cp.codeSize!.x.toInt(),
        cp.codeSize!.y.toInt(),
        colorNumber,
      );
      developer.debugger(
        when: fTestMode,
        message: "Penalty score: $penaltyScore",
      );
      if (penaltyScore < minPenaltyScore) {
        maskType = t;
        minPenaltyScore = penaltyScore;
      }
    }

    //mask all symbols with the selected mask pattern
    _maskSymbols(maskType, null, null);
    return maskType;
  }

  void _updateMasterMetadataPartII(int maskRef) {
    final partIILength = masterMetadataPart2Length ~/ 2; //partII net length
    final partII = JabDataBytes(Uint8List(partIILength));

    //set V and E
    final vLength = 10;
    final eLength = 6;
    final mskLength = 3;
    final v =
        ((symbolVersions[0].x.toInt() - 1) << 5) +
        (symbolVersions[0].y.toInt() - 1);
    final e1 = symbols[0].wcwr[0] - 3;
    final e2 = symbols[0].wcwr[1] - 4;
    _convertDecToBin(v, partII.content, 0, vLength);
    _convertDecToBin(e1, partII.content, vLength, 3);
    _convertDecToBin(e2, partII.content, vLength + 3, 3);

    //update masking reference in PartII
    _convertDecToBin(maskRef, partII.content, vLength + eLength, mskLength);

    //encode new PartII
    List<int> wcwr = [2, -1];
    final encodedPartII = _encodeLDPC(partII, wcwr);
    //update metadata
    symbols[0].metadata!.content.setRange(
      masterMetadataPart1Length,
      masterMetadataPart1Length + encodedPartII.length,
      encodedPartII.content,
    );
  }

  void _placeMasterMetadataPartII() {
    //rewrite metadata in master with mask information
    final nbOfBitsPerMod = math.log(colorNumber) ~/ math.log(2);
    var x = masterMetadataX;
    var y = masterMetadataY;
    var moduleCount = 0;
    //skip PartI and color palette
    final int colorPaletteSize = math.min(colorNumber - 2, 64 - 2);
    final moduleOffset =
        masterMetadataPart1ModuleNumber + colorPaletteSize * colorPaletteNumber;
    for (var i = 0; i < moduleOffset; i++) {
      moduleCount++;
      getNextMetadataModuleInMaster(
        symbols[0].sideSize.y.toInt(),
        symbols[0].sideSize.x.toInt(),
        moduleCount,
        () => x,
        (t) => x = t,
        () => y,
        (t) => y = t,
      );
    }
    //update PartII
    final partIIBitStart = masterMetadataPart1Length;
    final partIIBitEnd = masterMetadataPart1Length + masterMetadataPart2Length;
    var metadataIndex = partIIBitStart;
    while (metadataIndex < partIIBitEnd) {
      var colorIndex =
          symbols[0].matrix![y * symbols[0].sideSize.x.toInt() + x];
      for (var j = 0; j < nbOfBitsPerMod; j++) {
        if (metadataIndex < partIIBitEnd) {
          final bit = symbols[0].metadata!.data[metadataIndex];
          if (bit == 0) {
            colorIndex &= ~(1 << (nbOfBitsPerMod - 1 - j));
          } else {
            colorIndex |= 1 << (nbOfBitsPerMod - 1 - j);
          }
          metadataIndex++;
        } else {
          break;
        }
      }
      symbols[0].matrix![y * symbols[0].sideSize.x.toInt() + x] = colorIndex;
      moduleCount++;
      getNextMetadataModuleInMaster(
        symbols[0].sideSize.y.toInt(),
        symbols[0].sideSize.x.toInt(),
        moduleCount,
        () => x,
        (t) => x = t,
        () => y,
        (t) => y = t,
      );
    }
  }

  JabBitmap _createBitmap(_JabCode cp) {
    //create bitmap
    final width = cp.dimension! * cp.codeSize!.x.toInt();
    final height = cp.dimension! * cp.codeSize!.y.toInt();
    final bytesPerPixel = bitmapBitsPerPixel ~/ 8;
    final bytesPerRow = width * bytesPerPixel;

    final bitsPerPixel = bitmapBitsPerPixel;
    final bitsPerChannel = bitmapBitsPerChannel;
    final channelCount = bitmapChannelCount;

    final pixel = List<int>.filled(height * width * bytesPerPixel, 0);

    //place symbols in bitmap
    for (var k = 0; k < symbolNumber; k++) {
      //calculate the starting coordinates of the symbol matrix
      var startx = 0;
      var starty = 0;
      final col = jabSymbolPos[symbolPositions[k]].x.toInt() - cp.minX!;
      final row = jabSymbolPos[symbolPositions[k]].y.toInt() - cp.minY!;
      for (var c = 0; c < col; c++) {
        startx += cp.colWidth![c];
      }
      for (var r = 0; r < row; r++) {
        starty += cp.rowHeight![r];
      }

      //place symbol in the code
      final symbolWidth = symbols[k].sideSize.x.toInt();
      final symbolHeight = symbols[k].sideSize.y.toInt();
      for (var x = startx; x < (startx + symbolWidth); x++) {
        for (var y = starty; y < (starty + symbolHeight); y++) {
          //place one module in the bitmap
          int pIndex =
              symbols[k].matrix![(y - starty) * symbolWidth + (x - startx)];
          for (
            var i = y * cp.dimension!;
            i < (y * cp.dimension! + cp.dimension!);
            i++
          ) {
            for (
              var j = x * cp.dimension!;
              j < (x * cp.dimension! + cp.dimension!);
              j++
            ) {
              pixel[i * bytesPerRow + j * bytesPerPixel] = palette
                  .elementAt(pIndex)
                  .r; //R
              pixel[i * bytesPerRow + j * bytesPerPixel + 1] = palette
                  .elementAt(pIndex)
                  .b; //B
              pixel[i * bytesPerRow + j * bytesPerPixel + 2] = palette
                  .elementAt(pIndex)
                  .g; //G
              pixel[i * bytesPerRow + j * bytesPerPixel + 3] = 255; //A
            }
          }
        }
      }
    }

    return JabBitmap(
      width: width,
      height: height,
      bitsPerPixel: bitsPerPixel,
      bitsPerChannel: bitsPerChannel,
      channelCount: channelCount,
      pixel: pixel,
    );
  }
}

void getNextMetadataModuleInMaster(
  int matrixHeight,
  int matrixWidth,
  int nextModuleCount,
  int Function() x,
  void Function(int x) setX,
  int Function() y,
  void Function(int y) setY,
) {
  if (nextModuleCount % 4 == 0 || nextModuleCount % 4 == 2) {
    setY.call(matrixHeight - 1 - y.call());
  }
  if (nextModuleCount % 4 == 1 || nextModuleCount % 4 == 3) {
    setX.call(matrixWidth - 1 - x.call());
  }
  if (nextModuleCount % 4 == 0) {
    if (nextModuleCount <= 20 ||
        (nextModuleCount >= 44 && nextModuleCount <= 68) ||
        (nextModuleCount >= 96 && nextModuleCount <= 124) ||
        (nextModuleCount >= 156 && nextModuleCount <= 172)) {
      setY.call(y.call() + 1);
    } else if ((nextModuleCount > 20 && nextModuleCount < 44) ||
        (nextModuleCount > 68 && nextModuleCount < 96) ||
        (nextModuleCount > 124 && nextModuleCount < 156)) {
      setX.call(x.call() - 1);
    }
  }
  if (nextModuleCount == 44 ||
      nextModuleCount == 96 ||
      nextModuleCount == 156) {
    final tmp = x.call();
    setX.call(y.call());
    setY.call(tmp);
  }
}

void getColorPaletteIndex(List<int> index, int indexSize, int colorNumber) {
  for (var i = 0; i < indexSize; i++) {
    index[i] = i;
  }

  if (colorNumber < 128) {
    return;
  }

  final tmp = List<int>.generate(colorNumber, (i) => i);
  if (colorNumber == 128) {
    index
      ..setRange(0, 16, tmp.getRange(0, 16))
      ..setRange(16, 16 + 16, tmp.getRange(32, 32 + 16))
      ..setRange(32, 32 + 16, tmp.getRange(80, 80 + 16))
      ..setRange(48, 48 + 16, tmp.getRange(112, 112 + 16));
  } else if (colorNumber == 256) {
    index
      ..setRange(0, 4, tmp.getRange(0, 4))
      ..setRange(4, 4 + 4, tmp.getRange(8, 8 + 4))
      ..setRange(8, 8 + 4, tmp.getRange(20, 20 + 4))
      ..setRange(12, 12 + 4, tmp.getRange(28, 28 + 4))
      //
      ..setRange(16, 16 + 4, tmp.getRange(64, 64 + 4))
      ..setRange(20, 20 + 4, tmp.getRange(72, 72 + 4))
      ..setRange(24, 24 + 4, tmp.getRange(84, 84 + 4))
      ..setRange(28, 28 + 4, tmp.getRange(92, 92 + 4))
      //
      ..setRange(32, 32 + 4, tmp.getRange(160, 160 + 4))
      ..setRange(36, 36 + 4, tmp.getRange(168, 168 + 4))
      ..setRange(40, 40 + 4, tmp.getRange(180, 180 + 4))
      ..setRange(44, 44 + 4, tmp.getRange(188, 188 + 4))
      //
      ..setRange(48, 48 + 4, tmp.getRange(224, 224 + 4))
      ..setRange(52, 52 + 4, tmp.getRange(232, 232 + 4))
      ..setRange(56, 56 + 4, tmp.getRange(244, 244 + 4))
      ..setRange(60, 60 + 4, tmp.getRange(252, 252 + 4));
  }
}

class _JabCode {
  int? dimension;
  Vector2? codeSize;
  int? minX;
  int? minY;
  int? rows;
  int? cols;
  List<int>? rowHeight;
  List<int>? colWidth;

  _JabCode();
}

class JabSymbol {
  int index;

  final Vector2 sideSize;
  int host;
  final List<int> slaves;
  final List<int> wcwr;

  JabDataBytes? data;
  List<int>? dataMap;
  JabDataBytes? metadata;
  List<int>? matrix;

  JabSymbol({
    required this.index,
    required this.sideSize,
    required this.host,
    required this.slaves,
    required this.wcwr,
    required this.data,
    required this.dataMap,
    required this.metadata,
    required this.matrix,
  }) : assert(
         slaves.length == 4,
         "The slaves list must contain exactly 4 elements.",
       ),
       assert(
         wcwr.length == 2,
         "The wcwr list must contain exactly 2 elements.",
       );

  factory JabSymbol._empty() => JabSymbol(
    index: 0,
    sideSize: Vector2.zero(),
    host: 0,
    slaves: List.filled(4, 0),
    wcwr: List.filled(2, 0),
    data: null,
    dataMap: null,
    metadata: null,
    matrix: null,
  );

  @override
  String toString() {
    final buffer = StringBuffer()
      ..write("JabSymbol(")
      ..write("index: $index")
      ..write(", sideSize: $sideSize")
      ..write(", host: $host")
      ..write(", slaves: $slaves")
      ..write(", wcwr: $wcwr")
      ..write(", data: $data")
      ..write(", dataMap: $dataMap")
      ..write(", metadata: $metadata")
      ..write(", matrix: $matrix")
      ..write(")");
    return buffer.toString();
  }
}

class JabBitmap {
  final int width;
  final int height;

  final int bitsPerPixel;
  final int bitsPerChannel;
  final int channelCount;

  final List<int> pixel;

  const JabBitmap({
    required this.width,
    required this.height,
    required this.bitsPerPixel,
    required this.bitsPerChannel,
    required this.channelCount,
    required this.pixel,
  }) : assert(
         width > 0 && height > 0,
         "Width and height must be greater than 0.",
       );

  Uint8List encodePngSync() {
    final bytesPerPixel = channelCount;
    final bytesPerRow = width * bytesPerPixel;
    final image = img.Image(
      width: width,
      height: height,
      numChannels: channelCount,
    );
    for (final p in image) {
      final offset = p.y * bytesPerRow + p.x * bytesPerPixel;
      p
        ..r = pixel[offset]
        ..g = pixel[offset + 2]
        ..b = pixel[offset + 1]
        ..a = pixel[offset + 3];
    }
    return img.encodePng(image);
  }

  Future<Uint8List> encodePng() async => encodePngSync();
}
