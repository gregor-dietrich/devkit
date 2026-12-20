package inherit;

import dep.Api;

/** Reported: SpotBugs on the member annotation SuppressWarnings, of CLASS retention, inherited from an interface. */
public interface FromInterface extends Api {
  @SuppressWarnings("method")
  void method();

  @SuppressWarnings("enum")
  enum Kind {
    A
  }

  @SuppressWarnings("annotation type")
  @interface Tag {
  }
}
