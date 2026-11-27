package cases;

class ReassignedLocal {

  int run(final int limit) {
    int n = 0;
    n = limit;
    for (int i = 0; i < limit; i++) {
      n += i;
    }
    return n;
  }
}
