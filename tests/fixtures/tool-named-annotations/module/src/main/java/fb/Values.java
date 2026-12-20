package fb;

/** The annotations are named by their package, which the simple name SuppressFBWarnings does not tell apart. */
public class Values {
  /** Reported: SpotBugs, the value is a String, not the array SpotBugs expects, so it suppresses every finding. */
  @scalar.SuppressFBWarnings("EI_EXPOSE_REP")
  void scalarValue() {
  }

  /** Not reported: the value is an array, as SpotBugs' own; Checkstyle reads the name in the source. */
  @vector.SuppressFBWarnings("EI_EXPOSE_REP")
  void arrayValue() {
  }

  /** Not reported: no value is written, only the second element, so the class file has none. */
  @defaulted.SuppressFBWarnings(justification = "reason")
  void noValue() {
  }
}
