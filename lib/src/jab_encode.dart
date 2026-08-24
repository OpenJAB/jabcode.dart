import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'jab_data.dart';
import 'jab_return.dart';
import 'jabcode_constants.dart';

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

  factory JabEncode({
    required int colorNumber,
    required int symbolNumber,
    int? moduleSize,
    int? masterSymbolWidth,
    int? masterSymbolHeight,
    List<Vector2>? symbolVersions,
    List<int>? symbolErrorCorrectionLevels,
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
    }

    return JabEncode._(
      colorNumber: colorNumber,
      symbolNumber: symbolNumber,
      moduleSize: moduleSize ?? defaultModuleSize,
      masterSymbolWidth: masterSymbolWidth ?? 0,
      masterSymbolHeight: masterSymbolHeight ?? 0,
      palette: JabEncode._defaultPalette(colorNumber),
      symbolVersions:
          symbolVersions ?? List.filled(symbolNumber, Vector2.zero()),
      symbolEccLevels:
          symbolErrorCorrectionLevels ?? List.filled(symbolNumber, 0),
      symbolPositions: symbolPositions ?? List.filled(symbolNumber, 0),
      symbols: List.filled(symbolNumber, JabSymbol._empty()),
    ).._initSymbols();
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

    var index = 0;
    for (var i = 0; i < vr; i++) {
      final r = math.min((dr * i).toInt(), 255);
      for (var j = 0; j < vg; j++) {
        final g = math.min((dg * j).toInt(), 255);
        for (var k = 0; k < vb; k++) {
          final b = math.min((db * k).toInt(), 255);
          palette[index++] = (r: r, g: g, b: b);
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
              final tmpSymbol = symbols[k];
              symbols[k] = symbols[assignedSlaveIndex];
              symbols[assignedSlaveIndex] = tmpSymbol;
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
          int x_diff =
              jabSymbolPos[hpos].x.toInt() - jabSymbolPos[spos].x.toInt();
          int y_diff =
              jabSymbolPos[hpos].y.toInt() - jabSymbolPos[spos].y.toInt();

          if (x_diff == 0 &&
              symbolVersions[i].x != symbolVersions[slaveIndex].x) {
            throw JabReturnException(
              "Slave symbol at position $spos has different side version in X direction as its host symbol at position $hpos",
            );
          }
          if (y_diff == 0 &&
              symbolVersions[i].y != symbolVersions[slaveIndex].y) {
            throw JabReturnException(
              "Slave symbol at position $spos has different side version in Y direction as its host symbol at position $hpos",
            );
          }
        }
      }
    }
  }

  JabBitmap encode(JabData data) {
    if (data.data.isEmpty) {
      throw JabReturnException("Data string is empty");
    }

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
    	if(!setSlaveMetadata(enc))
    	{
    		free(encodedData);
    		return 1;
    	}
    	//assign encoded data into symbols
    	if(!fitDataIntoSymbols(enc, encodedData))
    	{
    		free(encodedData);
    		return 4;
    	}
    	free(encodedData);
    	//set master metadata
    	if(!isDefaultMode(enc))
    	{
    		if(!encodeMasterMetadata(enc))
    		{
    			JAB_REPORT_ERROR(("Encoding master symbol metadata failed"))
                return 1;
    		}
    	}

        //encode each symbol in turn
        for(jab_int32 i=0; i<enc->symbol_number; i++)
        {
            //error correction for data
            jab_data* ecc_encoded_data = encodeLDPC(enc->symbols[i].data, enc->symbols[i].wcwr);
            if(ecc_encoded_data == NULL)
            {
                JAB_REPORT_ERROR(("LDPC encoding for the data in symbol %d failed", i))
                return 1;
            }
            //interleave
            interleaveData(ecc_encoded_data);
            //create Matrix
            jab_boolean cm_flag = createMatrix(enc, i, ecc_encoded_data);
            free(ecc_encoded_data);
            if(!cm_flag)
            {
    			JAB_REPORT_ERROR(("Creating matrix for symbol %d failed", i))
    			return 1;
    		}
        }

        //mask all symbols in the code
        jab_code* cp = getCodePara(enc);
        if(!cp)
        {
    		return 1;
        }
        if(isDefaultMode(enc))	//default mode
    	{
    		maskSymbols(enc, DEFAULT_MASKING_REFERENCE, 0, 0);
    	}
    	else
    	{
    		jab_int32 mask_reference = maskCode(enc, cp);
    		if(mask_reference < 0)
    		{
    			free(cp->row_height);
    			free(cp->col_width);
    			free(cp);
    			return 1;
    		}
    #if TEST_MODE
    		JAB_REPORT_INFO(("mask reference: %d", mask_reference))
    #endif
    		if(mask_reference != DEFAULT_MASKING_REFERENCE)
    		{
    			//re-encode PartII of master symbol metadata
    			updateMasterMetadataPartII(enc, mask_reference);
    			//update the masking reference in master symbol metadata
    			placeMasterMetadataPartII(enc);
    		}
    	}

        //create the code bitmap
        jab_boolean cb_flag = createBitmap(enc, cp);
        free(cp->row_height);
        free(cp->col_width);
        free(cp);
        if(!cb_flag)
    	{
    		JAB_REPORT_ERROR(("Creating the code bitmap failed"))
    		return 1;
    	}
        return 0;
  }

  (List<int>, int) _analyzeInputData(JabData input) {
    var encodeSeqLength = encMax;
    final currSeqLen = List<int>.filled((input.length + 2) * 14, 0);
    final prevMode = List<int>.filled((2 * input.length + 2) * 14, 0);
    for (var i = 0; i < (2 * input.length + 2) * 14; i++) {
      prevMode[i] = encMax ~/ 2;
    }

    final switchMode = List<int>.filled(28, 0);
    for (var i = 0; i < 28; i++) {
      switchMode[i] = encMax ~/ 2;
    }
    final tempSwitchMode = List<int>.filled(28, 0);
    for (var i = 0; i < 28; i++) {
      tempSwitchMode[i] = encMax ~/ 2;
    }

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

  JabData _encodeData(JabData data, int encodedLength, List<int> encodeSeq) {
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
              encodedData,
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
              encodedData,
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
                encodedData,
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
              encodedData,
              position,
              4,
            );
            position += 4;
            if (byteCounter > 15) {
              if (byteCounter <= 8207) //8207=2^13+15; if number of bytes exceeds 8207, encoder shall shift to byte mode again from upper case mode && byte_counter < 8207
              {
                _convertDecToBin(
                  byteCounter - 15 - 1,
                  encodedData,
                  position,
                  13,
                );
              } else {
                _convertDecToBin(8191, encodedData, position, 13);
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
                encodedData,
                position,
                7,
              ); // shift from upper case to byte
              position += 7;
            }
            if (encodeSeq[counter - (byteOffset - byteCounter)] == 2 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 9) {
              _convertDecToBin(
                60,
                encodedData,
                position,
                5,
              ); // shift from numeric to byte
              position += 5;
            }
            if (encodeSeq[counter - (byteOffset - byteCounter)] == 5 ||
                encodeSeq[counter - (byteOffset - byteCounter)] == 12) {
              _convertDecToBin(
                252,
                encodedData,
                position,
                8,
              ); // shift from alphanumeric to byte
              position += 8;
            }
            _convertDecToBin(
              byteCounter > 15 ? 0 : byteCounter,
              encodedData,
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
                  encodedData,
                  position,
                  13,
                );
              } else //number exceeds 2^13 + 15
              {
                _convertDecToBin(8191, encodedData, position, 13);
              }
              position += 13;
            }
            factor++;
          }
          if (characterSize[encodeSeq[counter + 1] % 7] < encMax) {
            _convertDecToBin(
              tmp,
              encodedData,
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

  void _convertDecToBin(
    int dec,
    JabDataBytes bin,
    int startPosition,
    int length,
  ) {
    if (dec < 0) dec += 256;
    for (var j = 0; j < length; j++) {
      final t = dec % 2;
      bin.content[startPosition + length - 1 - j] = t;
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
      if (isDefaultMode()) {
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

  bool isDefaultMode() {
    return colorNumber == 8 &&
        (symbolEccLevels[0] == 0 || symbolEccLevels[0] == defaultEccLevel);
  }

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
}

class JabSymbol {
  int index;

  final Vector2 sideSize;
  int host;
  final List<int> slaves;
  final List<int> wcwr;

  final String? data;
  final List<int>? dataMap;
  final String? metadata;
  final List<int>? matrix;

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
}
