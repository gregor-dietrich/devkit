package cases;

import org.jboss.logging.Logger;

class ChainedLiterals {

  private static final Logger LOG = Logger.getLogger(ChainedLiterals.class);

  void run(final String id, final Exception e) {
    LOG.infof("Import " + "of " + id);
  }
}
