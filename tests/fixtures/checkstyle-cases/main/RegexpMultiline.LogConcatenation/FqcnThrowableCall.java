package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnThrowableCall {

  private static final Logger LOG = Logger.getLogger(FqcnThrowableCall.class);

  private static final String FQCN = "cases.Wrapper";

  void run(final String name, final Throwable e) {
    LOG.logf(FQCN, Level.ERROR, e.getCause(), "x " + name);
  }
}
