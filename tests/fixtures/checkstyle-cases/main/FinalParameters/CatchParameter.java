package cases;

class CatchParameter {

  int run() {
    try {
      return 1;
    } catch (RuntimeException e) {
      throw e;
    }
  }
}
