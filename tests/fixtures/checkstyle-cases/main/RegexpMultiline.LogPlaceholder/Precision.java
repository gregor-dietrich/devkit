package cases;

import org.jboss.logging.Logger;

class Precision {

  private static final Logger LOG = Logger.getLogger(Precision.class);

  void run(final long n, final Exception e) {
    LOG.infof("Took %.2f s", n / 1e3);
  }
}
