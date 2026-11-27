package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelArgument {

  private static final Logger LOG = Logger.getLogger(LevelArgument.class);

  void run(final String id, final Exception e) {
    LOG.log(Level.INFO, "Import of " + id);
  }
}
