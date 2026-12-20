package dep;

/** Stub of a library class whose compareTo carries an annotation that its subclasses inherit through a bridge. */
public class Lib {
  @Base.SuppressWarnings("lib")
  public int compareTo(final String other) {
    return 0;
  }
}
