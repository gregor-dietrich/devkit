package inherit;

import dep.Base;
import java.util.Map;

/** Reported: SpotBugs, for each place, on the member annotation SuppressWarnings inherited from a class. */
public class FromClass extends Base {
  @SuppressWarnings("field")
  int field;

  @SuppressWarnings("constructor")
  FromClass(final int n) {
  }

  /** The parameters are an array and a nested type, which the place names as the class file does. */
  @SuppressWarnings("method")
  void method(final int[] a, final Map.Entry<String, String> e, @SuppressWarnings("parameter") final String s) {
  }

  @SuppressWarnings("nested class")
  static class Nested {
  }
}
