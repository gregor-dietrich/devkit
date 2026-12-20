package inherit;

import dep.Base.SuppressWarnings;

/** Reported once: SpotBugs on compareTo, not again on the bridge compareTo(java.lang.Object) javac adds. */
public class Compare implements Comparable<Compare> {
  @SuppressWarnings("compare")
  @Override
  public int compareTo(final Compare other) {
    return 0;
  }
}
