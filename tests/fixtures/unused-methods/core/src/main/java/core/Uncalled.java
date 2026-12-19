package core;

/** Rules: uncalled methods of every kind are reported. */
public abstract class Uncalled {
  /** Reported: abstract. */
  public abstract void abstractUnused();

  /** Reported: protected. */
  protected void protectedUnused() {
  }

  /** Reported: only pong calls it, and only ping calls pong. */
  public void ping() {
    pong();
  }

  /** Reported: only ping calls it, and only pong calls ping. */
  public void pong() {
    ping();
  }

  /** Rule: the kinds of interface methods. */
  public interface Port {
    /** Reported: interface method. */
    void interfaceUnused();

    /** Reported: default method. */
    default void defaultUnused() {
    }

    /** Reported: static interface method. */
    static void staticUnused() {
    }
  }
}
