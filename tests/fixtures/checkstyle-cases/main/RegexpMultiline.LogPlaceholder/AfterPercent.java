package cases;

import org.jboss.logging.Logger;

class AfterPercent {

  private static final Logger LOG = Logger.getLogger(AfterPercent.class);

  void run(final long n, final Exception e) {
    LOG.infof("100%% of %d rows", n);
  }
}
