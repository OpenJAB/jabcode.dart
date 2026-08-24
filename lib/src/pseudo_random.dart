const uint32Max = 4294967295;

var _lcg64Seed = 42;

int temper(int x) {
  x ^= x >>> 11;
  x ^= x << 7 & 0x9D2C5680;
  x ^= x << 15 & 0xEFC60000;
  x ^= x >>> 18;
  return x;
}

int lcg64Temper() {
  _lcg64Seed = 6364136223846793005 * _lcg64Seed + 1;
  return temper(_lcg64Seed >>> 32);
}

void setSeed(int seed) {
  _lcg64Seed = seed;
}
