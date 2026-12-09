package cases;

import org.jboss.logging.Logger;

class ConcatenatedLiteral {

  private static final Logger LOG = Logger.getLogger(ConcatenatedLiteral.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %s of " + "%d rows", n, n);
  }
}
