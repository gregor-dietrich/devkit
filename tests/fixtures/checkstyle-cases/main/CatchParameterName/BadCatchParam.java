package cases;

class BadCatchParam {

  void run() throws Exception {
    try {
      throw new Exception("x");
    } catch (final Exception Bad_ex) {
      throw Bad_ex;
    }
  }
}
