package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelCall {

  private static final Logger LOG = Logger.getLogger(LevelCall.class);

  void run(final String name) {
    LOG.logf(getLevel(), "x " + name);
  }

  private Level getLevel() {
    return Level.INFO;
  }
}
