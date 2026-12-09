package cases;

import java.util.Locale;
import org.jboss.logging.Logger;

class PlaceholderFormattedArgument {

  private static final Logger LOG = Logger.getLogger(PlaceholderFormattedArgument.class);

  void run(final long n, final Exception e) {
    LOG.infof("Imported %s rows", String.format(Locale.ROOT, "%,d", n));
  }
}
