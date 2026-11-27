package cases;

import org.jboss.logging.Logger;

class StringFormat {

  private static final Logger LOG = Logger.getLogger(StringFormat.class);

  void run(final String id, final Exception e) {
    LOG.info(String.format("Import of %s", id));
  }
}
