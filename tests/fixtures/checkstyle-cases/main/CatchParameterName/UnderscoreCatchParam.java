package cases;

class UnderscoreCatchParam {

  void run() throws Exception {
    try {
      throw new Exception("x");
    } catch (final Exception bad_ex) {
      throw bad_ex;
    }
  }
}
