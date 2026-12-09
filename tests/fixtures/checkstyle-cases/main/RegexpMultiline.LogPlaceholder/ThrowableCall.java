package cases;

import org.jboss.logging.Logger;

class ThrowableCall {

  private static final Logger LOG = Logger.getLogger(ThrowableCall.class);

  void run(final long n, final Exception e) {
    LOG.errorf(e.getCause(), "Import of %d rows failed", n);
  }
}
