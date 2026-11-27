package cases;

class SystemProperty {

  void run(final String id) {
    final String dir = System.getProperty("java.io.tmpdir");
    dir.length();
  }
}
