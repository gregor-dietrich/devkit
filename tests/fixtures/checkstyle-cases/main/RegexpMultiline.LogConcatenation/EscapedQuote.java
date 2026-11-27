package cases;

import org.jboss.logging.Logger;

class EscapedQuote {

  private static final Logger LOG = Logger.getLogger(EscapedQuote.class);

  void run(final String id, final Exception e) {
    LOG.infof("Import of \"" + id);
  }
}
