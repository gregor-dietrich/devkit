package cases;

import org.jboss.logging.Logger;

class Hex {

  private static final Logger LOG = Logger.getLogger(Hex.class);

  void run(final long n, final Exception e) {
    LOG.debugf("Flags %x", n);
  }
}
