package u;

/** Listed, once: its member, local and anonymous classes are not top-level. */
public class Nest {
  /** Not listed: a member class. */
  static class Member {
  }

  Object make() {
    // Not listed: a local class.
    class Local {
    }

    // Not listed: an anonymous class.
    return new Object() {
      private final Object local = new Local();
    };
  }
}
