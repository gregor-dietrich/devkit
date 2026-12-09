package cases;

import java.util.Locale;
import org.jboss.logging.Logger;

class PlaceholderRootLocale {

  private static final Logger LOG = Logger.getLogger(PlaceholderRootLocale.class);

  void run(final long n, final Exception e) {
    final String rows = String.format(Locale.ROOT, "%,d", n);
    LOG.infof("Imported %s rows", rows);
  }
}
