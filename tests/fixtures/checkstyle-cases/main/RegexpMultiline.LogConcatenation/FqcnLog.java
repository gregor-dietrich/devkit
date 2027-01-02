package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnLog {

  private static final Logger LOG = Logger.getLogger(FqcnLog.class);

  private static final String FQCN = "cases.Wrapper";

  void run(final Level level, final String name, final Throwable e) {
    LOG.log(FQCN, level, name + " failed", null, e);
  }
}
