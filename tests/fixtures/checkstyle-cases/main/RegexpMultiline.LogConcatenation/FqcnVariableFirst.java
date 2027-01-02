package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnVariableFirst {

  private static final Logger LOG = Logger.getLogger(FqcnVariableFirst.class);

  private static final String FQCN = "cases.Wrapper";

  void run(final Level level, final String name, final Throwable e) {
    LOG.logf(FQCN, Level.WARN, null, name + " failed");
  }
}
