package cases;

import org.jboss.logging.Logger;

class ThrowableFirst {

  private static final Logger LOG = Logger.getLogger(ThrowableFirst.class);

  void run(final long n, final Exception e) {
    LOG.errorf(e, "Import of %d rows failed", n);
  }
}
