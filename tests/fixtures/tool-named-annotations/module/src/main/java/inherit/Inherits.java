package inherit;

import dep.Lib;

/**
 * Not reported: the class declares no method, javac adds the bridge compareTo(java.lang.Object), and copies to it the
 * annotation of Lib.compareTo(String), which leaves nothing in this source to remove.
 */
public class Inherits extends Lib implements Comparable<String> {
}
