package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnLiteral {

  private static final Logger LOG = Logger.getLogger(FqcnLiteral.class);

  void run(final Level level, final String name, final Throwable e) {
    LOG.logf("cases.Wrapper", Logger.Level.WARN, e, "Import of " + name);
  }
}
