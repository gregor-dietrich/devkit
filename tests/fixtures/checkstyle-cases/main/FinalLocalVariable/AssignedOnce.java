package cases;

class AssignedOnce {

  int run(final boolean flag) {
    int n;
    if (flag) {
      n = 1;
    } else {
      n = 2;
    }
    return n;
  }
}
