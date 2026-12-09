package cases;

import org.jboss.logging.Logger;

class UpperCaseString {

  private static final Logger LOG = Logger.getLogger(UpperCaseString.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %S", n);
  }
}
