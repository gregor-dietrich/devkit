package app;

import core.Service;

/** Rule: an override of a method of another module is not reported. */
public class Extended extends Service {
  @Override
  public void crossModule() {
  }

  /** Reported: overrides nothing; Service.crossModule() takes no parameters, this one does. */
  public void crossModule(final int times) {
  }
}
