package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnClassNameCall {

  private static final Logger LOG = Logger.getLogger(FqcnClassNameCall.class);

  private static final Level LOG_LEVEL = Level.WARN;

  void run(final String name, final Throwable e) {
    LOG.logf(getClass().getName(), LOG_LEVEL, e, "x " + name);
  }
}
