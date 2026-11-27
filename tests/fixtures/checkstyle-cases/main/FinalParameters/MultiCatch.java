package cases;

class MultiCatch {

  int run() {
    try {
      return 1;
    } catch (IllegalStateException | IllegalArgumentException e) {
      throw e;
    }
  }
}
