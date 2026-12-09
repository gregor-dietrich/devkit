package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelAndThrowable {

  private static final Logger LOG = Logger.getLogger(LevelAndThrowable.class);

  void run(final long n, final Exception e) {
    LOG.logf(Level.ERROR, e, "Import of %d rows failed", n);
  }
}
