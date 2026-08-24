import 'jabcode_constants.dart';

const w1 = 100;
const w2 = 3;
const w3 = 3;

int evaluateMask(List<int> matrix, int width, int height, int colorNumber) {
  return applyRule1(matrix, width, height, colorNumber) +
      applyRule2(matrix, width, height) +
      applyRule3(matrix, width, height);
}

int applyRule1(List<int> matrix, int width, int height, int colorNumber) {
  int fp0_c1;
  int fp0_c2;
  int fp1_c1;
  int fp1_c2;
  int fp2_c1;
  int fp2_c2;
  int fp3_c1;
  int fp3_c2;

  if (colorNumber == 2) //two colors: black(000) white(111)
  {
    fp0_c1 = 0;
    fp0_c2 = 1;
    fp1_c1 = 1;
    fp1_c2 = 0;
    fp2_c1 = 1;
    fp2_c2 = 0;
    fp3_c1 = 1;
    fp3_c2 = 0;
  } else if (colorNumber == 4) {
    fp0_c1 = 0;
    fp0_c2 = 3;
    fp1_c1 = 1;
    fp1_c2 = 2;
    fp2_c1 = 2;
    fp2_c2 = 1;
    fp3_c1 = 3;
    fp3_c2 = 0;
  } else {
    fp0_c1 = fp0CoreColor;
    fp0_c2 = 7 - fp0CoreColor;
    fp1_c1 = fp1CoreColor;
    fp1_c2 = 7 - fp1CoreColor;
    fp2_c1 = fp2CoreColor;
    fp2_c2 = 7 - fp2CoreColor;
    fp3_c1 = fp3CoreColor;
    fp3_c2 = 7 - fp3CoreColor;
  }

  var score = 0;
  for (var i = 0; i < height; i++) {
    for (var j = 0; j < width; j++) {
      if (j >= 2 && j <= width - 3 && i >= 2 && i <= height - 3) {
        if (matrix[i * width + j - 2] == fp0_c1 && //finder pattern 0
            matrix[i * width + j - 1] == fp0_c2 &&
            matrix[i * width + j] == fp0_c1 &&
            matrix[i * width + j + 1] == fp0_c2 &&
            matrix[i * width + j + 2] == fp0_c1 &&
            matrix[(i - 2) * width + j] == fp0_c1 &&
            matrix[(i - 1) * width + j] == fp0_c2 &&
            matrix[i * width + j] == fp0_c1 &&
            matrix[(i + 1) * width + j] == fp0_c2 &&
            matrix[(i + 2) * width + j] == fp0_c1) {
          score++;
        } else if (matrix[i * width + j - 2] == fp1_c1 && //finder pattern 1
            matrix[i * width + j - 1] == fp1_c2 &&
            matrix[i * width + j] == fp1_c1 &&
            matrix[i * width + j + 1] == fp1_c2 &&
            matrix[i * width + j + 2] == fp1_c1 &&
            matrix[(i - 2) * width + j] == fp1_c1 &&
            matrix[(i - 1) * width + j] == fp1_c2 &&
            matrix[i * width + j] == fp1_c1 &&
            matrix[(i + 1) * width + j] == fp1_c2 &&
            matrix[(i + 2) * width + j] == fp1_c1) {
          score++;
        } else if (matrix[i * width + j - 2] == fp2_c1 && //finder pattern 2
            matrix[i * width + j - 1] == fp2_c2 &&
            matrix[i * width + j] == fp2_c1 &&
            matrix[i * width + j + 1] == fp2_c2 &&
            matrix[i * width + j + 2] == fp2_c1 &&
            matrix[(i - 2) * width + j] == fp2_c1 &&
            matrix[(i - 1) * width + j] == fp2_c2 &&
            matrix[i * width + j] == fp2_c1 &&
            matrix[(i + 1) * width + j] == fp2_c2 &&
            matrix[(i + 2) * width + j] == fp2_c1) {
          score++;
        } else if (matrix[i * width + j - 2] == fp3_c1 && //finder pattern 3
            matrix[i * width + j - 1] == fp3_c2 &&
            matrix[i * width + j] == fp3_c1 &&
            matrix[i * width + j + 1] == fp3_c2 &&
            matrix[i * width + j + 2] == fp3_c1 &&
            matrix[(i - 2) * width + j] == fp3_c1 &&
            matrix[(i - 1) * width + j] == fp3_c2 &&
            matrix[i * width + j] == fp3_c1 &&
            matrix[(i + 1) * width + j] == fp3_c2 &&
            matrix[(i + 2) * width + j] == fp3_c1) {
          score++;
        }
      }
    }
  }
  return w1 * score;
}

int applyRule2(List<int> matrix, int width, int height)
{
	var score = 0;
	for(var i=0; i<height-1; i++)
	{
		for(var j=0; j<width-1; j++)
		{
			if(matrix[i * width + j] != -1 && matrix[i * width + (j + 1)] != -1 &&
			   matrix[(i + 1) * width + j] != -1 && matrix[(i + 1) * width + (j + 1)] != -1)
			{
				if(matrix[i * width + j] == matrix[i * width + (j + 1)] &&
				   matrix[i * width + j] == matrix[(i + 1) * width + j] &&
				   matrix[i * width + j] == matrix[(i + 1) * width + (j + 1)]) {
				  score++;
				}
			}
		}
	}
	return w2 * score;
}

int applyRule3(List<int>matrix, int width, int height)
{
	var score = 0;
	for(var k=0; k<2; k++)
	{
		var maxi;
		var maxj;
		if(k == 0)	//horizontal scan
		{
			maxi = height;
			maxj = width;
		}
		else		//vertical scan
		{
			maxi = width;
			maxj = height;
		}
		for(var i=0; i<maxi; i++)
		{
			var sameColorCount = 0;
			var preColor = -1;
			for(var j=0; j<maxj; j++)
			{
				final curColor = ( k == 0 ? matrix[i * width + j] : matrix[j * width + i] );
				if(curColor != -1)
				{
					if(curColor == preColor) {
					  sameColorCount++;
					} else
					{
						if(sameColorCount >= 5) {
						  score += w3 + (sameColorCount - 5);
						}
						sameColorCount = 1;
						preColor = curColor;
					}
				}
				else
				{
					if(sameColorCount >= 5) {
					  score += w3 + (sameColorCount - 5);
					}
					sameColorCount = 0;
					preColor = -1;
				}
			}
			if(sameColorCount >= 5) {
			  score += w3 + (sameColorCount - 5);
			}
		}
	}
	return score;
}
