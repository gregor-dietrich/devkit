package cases;

import static io.quarkus.logging.LogX.infof;

class QuarkusLogNeighbour {

  void run(final int n) {
    infof("x %s", n);
  }
}
