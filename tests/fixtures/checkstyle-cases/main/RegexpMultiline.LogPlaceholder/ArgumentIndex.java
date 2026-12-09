package cases;

import org.jboss.logging.Logger;

class ArgumentIndex {

  private static final Logger LOG = Logger.getLogger(ArgumentIndex.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %1$d rows", n);
  }
}
