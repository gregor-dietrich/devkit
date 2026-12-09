package cases;

import org.jboss.logging.Logger;

class PlaceholderPercent {

  private static final Logger LOG = Logger.getLogger(PlaceholderPercent.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %s%% of the rows, 100%% done", n);
  }
}
