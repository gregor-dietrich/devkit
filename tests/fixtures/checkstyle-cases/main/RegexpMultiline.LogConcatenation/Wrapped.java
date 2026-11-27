package cases;

import org.jboss.logging.Logger;

class Wrapped {

  private static final Logger LOG = Logger.getLogger(Wrapped.class);

  void run(final String id, final Exception e) {
    LOG.infof(
        "Import of "
            + id);
  }
}
