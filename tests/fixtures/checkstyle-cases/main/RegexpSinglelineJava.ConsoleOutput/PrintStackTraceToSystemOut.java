package cases;

class PrintStackTraceToSystemOut {

  void run(final Exception e) {
    e.printStackTrace(System.out);
  }
}
