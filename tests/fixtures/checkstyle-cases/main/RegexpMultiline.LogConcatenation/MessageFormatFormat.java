package cases;

import java.text.MessageFormat;
import org.jboss.logging.Logger;

class MessageFormatFormat {

  private static final Logger LOG = Logger.getLogger(MessageFormatFormat.class);

  void run(final String id, final Exception e) {
    LOG.info(MessageFormat.format("Import of {0}", id));
  }
}
