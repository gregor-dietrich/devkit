package cases;

import org.jboss.logging.Logger;

class PlaceholderNonFormatCall {

  private static final Logger LOG = Logger.getLogger(PlaceholderNonFormatCall.class);

  void run(final long n, final Exception e) {
    LOG.info("Imported %d rows");
  }
}
