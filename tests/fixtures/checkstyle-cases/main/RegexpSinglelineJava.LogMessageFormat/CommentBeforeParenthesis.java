package cases;

import org.jboss.logging.Logger;

class CommentBeforeParenthesis {

  private static final Logger LOG = Logger.getLogger(CommentBeforeParenthesis.class);

  void run(final String x) {
    LOG.infov/* c */("value {0}", x);
  }
}
