package cases;

import io.quarkus.logging.*;

class QuarkusLogPackageWildcard {

  void run(final int n) {
    Log.infof("x %s", n);
  }
}
