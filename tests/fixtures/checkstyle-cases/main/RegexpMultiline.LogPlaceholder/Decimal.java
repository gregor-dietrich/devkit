package cases;

import org.jboss.logging.Logger;

class Decimal {

  private static final Logger LOG = Logger.getLogger(Decimal.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %d rows", n);
  }
}
