package cases;

import org.jboss.logging.Logger;

class PlaceholderLineSeparator {

  private static final Logger LOG = Logger.getLogger(PlaceholderLineSeparator.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported%n%s rows", n);
  }
}
