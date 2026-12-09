package cases;

import org.jboss.logging.Logger;

class PlaceholderRelativeIndex {

  private static final Logger LOG = Logger.getLogger(PlaceholderRelativeIndex.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %s, that is %<s rows", n);
  }
}
