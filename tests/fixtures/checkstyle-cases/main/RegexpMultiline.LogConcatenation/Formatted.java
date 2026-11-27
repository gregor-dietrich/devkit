package cases;

import org.jboss.logging.Logger;

class Formatted {

  private static final Logger LOG = Logger.getLogger(Formatted.class);

  void run(final String id, final Exception e) {
    LOG.info("Import of %s".formatted(id));
  }
}
