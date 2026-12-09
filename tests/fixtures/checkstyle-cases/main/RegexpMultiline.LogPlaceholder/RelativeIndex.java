package cases;

import org.jboss.logging.Logger;

class RelativeIndex {

  private static final Logger LOG = Logger.getLogger(RelativeIndex.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %s, that is %<d rows", n);
  }
}
