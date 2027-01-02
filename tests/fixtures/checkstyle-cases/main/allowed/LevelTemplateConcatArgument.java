package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class LevelTemplateConcatArgument {

  private static final Logger LOG = Logger.getLogger(LevelTemplateConcatArgument.class);

  private static final String FQCN = "cases.Wrapper";

  private static final String TEMPLATE = "sum %s";

  private static final String ERROR = "%s %s";

  void run(final Level level, final Throwable e, final int a, final int b) {
    LOG.logf(level, e, TEMPLATE, a + b);
    LOG.logf(Level.WARN, e, TEMPLATE, a + b);
    LOG.logf(Logger.Level.WARN, e, TEMPLATE, a + b);
    LOG.logf(FQCN, level, e, "a %s", a + b);
    LOG.log(level, TEMPLATE, e);
    LOG.logf(level, ERROR, a, "b" + b);
    LOG.logf(Level.WARN, ERROR, a, "b" + b);
    LOG.logf(Logger.Level.WARN, ERROR, a, "b" + b);
    LOG.logf(getLevel(), "a %s", a + b);
  }

  private Level getLevel() {
    return Level.WARN;
  }
}
