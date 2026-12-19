package app;

import core.Overrides;
import core.Service;

/** Rules: calls from another module. */
public class Main {
  public static void main(final String[] args) {
    final Service service = new Service();
    service.crossModule();
    service.usesLambda();
    new Overrides().exercise();
  }

  /** Reported: nobody calls it. */
  public void unusedInApp() {
  }
}
