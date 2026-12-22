package u;

import org.jspecify.annotations.NullMarked;

/** Listed: a mark on a nested class does not cover the outer one. */
public class OnNested {
  @NullMarked
  static class Member {
  }
}
