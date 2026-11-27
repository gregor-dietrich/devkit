package cases;

import org.jboss.logging.Logger;

class TextBlock {

  private static final Logger LOG = Logger.getLogger(TextBlock.class);

  void run(final String id, final Exception e) {
    LOG.info(
        """
        Import of
        """
            + id);
  }
}
