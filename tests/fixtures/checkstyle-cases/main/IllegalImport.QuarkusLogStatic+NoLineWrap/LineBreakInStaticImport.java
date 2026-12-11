package cases;

import static io.quarkus
    .logging.Log.infof;

class LineBreakInStaticImport {

  void run(final int n) {
    infof("x %s", n);
  }
}
