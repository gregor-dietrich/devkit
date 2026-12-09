package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelArgument {

  private static final Logger LOG = Logger.getLogger(LevelArgument.class);

  void run(final long n, final Exception e) {
    LOG.logf(Level.INFO, "Imported %d rows", n);
  }
}
