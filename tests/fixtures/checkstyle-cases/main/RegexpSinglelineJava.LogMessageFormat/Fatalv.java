package cases;

import org.jboss.logging.Logger;

class Fatalv {

  private static final Logger LOG = Logger.getLogger(Fatalv.class);

  void run(final String id, final Exception e) {
    LOG.fatalv("Import of {0}", id);
  }
}
