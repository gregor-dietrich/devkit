package cases;

import org.jboss.logging.Logger;

class Grouping {

  private static final Logger LOG = Logger.getLogger(Grouping.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %,d rows", n);
  }
}
