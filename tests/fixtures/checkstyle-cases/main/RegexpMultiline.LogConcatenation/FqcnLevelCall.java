package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnLevelCall {

  private static final Logger LOG = Logger.getLogger(FqcnLevelCall.class);

  private static final String FQCN = "cases.Wrapper";

  void run(final String name, final Throwable e) {
    LOG.logf(FQCN, getLevel(), e, "x " + name);
  }

  private Level getLevel() {
    return Level.WARN;
  }
}
