package cases;

import org.jboss.logging.Logger;

class DateTime {

  private static final Logger LOG = Logger.getLogger(DateTime.class);

  void run(final long n, final Exception e) {
    LOG.infof("Year %tY", n);
  }
}
