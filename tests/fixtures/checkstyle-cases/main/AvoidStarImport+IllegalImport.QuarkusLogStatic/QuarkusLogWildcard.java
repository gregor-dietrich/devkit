package cases;

import static io.quarkus.logging.Log.*;

class QuarkusLogWildcard {

  void run(final int n) {
    infof("x %s", n);
  }
}
