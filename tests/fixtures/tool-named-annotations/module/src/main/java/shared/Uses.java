package shared;

/** Reported: SpotBugs on a class and a method, SuppressWarnings being shared.SuppressWarnings in this package. */
@SuppressWarnings("class")
public class Uses {
  @SuppressWarnings("method")
  void method() {
  }
}
