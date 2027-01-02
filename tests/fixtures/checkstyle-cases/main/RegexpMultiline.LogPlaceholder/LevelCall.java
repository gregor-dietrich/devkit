package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelCall {

  private static final Logger LOG = Logger.getLogger(LevelCall.class);

  void run(final long n) {
    LOG.logf(getLevel(), "Imported %d rows", n);
  }

  private Level getLevel() {
    return Level.INFO;
  }
}
