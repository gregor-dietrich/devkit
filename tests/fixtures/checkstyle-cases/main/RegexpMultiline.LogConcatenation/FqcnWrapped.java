package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnWrapped {

  private static final Logger LOG = Logger.getLogger(FqcnWrapped.class);

  private static final String FQCN = "cases.Wrapper";

  void run(final Level level, final String name, final Throwable e) {
    LOG.logf(
        FQCN,
        level,
        e,
        "Import of "
            + name);
  }
}
