package cases;

import org.jboss.logging.Logger;

class WrappedTemplate {

  private static final Logger LOG = Logger.getLogger(WrappedTemplate.class);

  void run(final long n, final Exception e) {
    LOG.warnf(
        "Imported %d rows", n);
  }
}
