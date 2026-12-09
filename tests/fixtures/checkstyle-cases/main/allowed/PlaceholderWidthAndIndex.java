package cases;

import org.jboss.logging.Logger;

class PlaceholderWidthAndIndex {

  private static final Logger LOG = Logger.getLogger(PlaceholderWidthAndIndex.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %-10s rows, %1$s in all", n);
  }
}
