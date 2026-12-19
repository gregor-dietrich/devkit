package core;

import p.B;
import q.C;

/** Rules: what a call reaches or hides through overrides and inherited declarations. */
public class Dispatch {
  /** Not reported: called from Overrides. */
  public void exercise() {
    new Heir().called();
    new Both().foo();
    new C().m();
    new B().callsPm();
    final Gate gate = new Leaf();
    gate.open();
    gate.close();
  }

  /** Not reported: only called from the generated class gen.Generated. */
  public void fromGenerated() {
  }

  /** Not reported: only called from the static initialiser. */
  public static void fromStaticInit() {
  }

  /** Not reported: only called from the field initialiser. */
  public static int fromFieldInit() {
    return 1;
  }

  /** The initialisers. */
  public static class Init {
    static {
      fromStaticInit();
    }

    public final int value = fromFieldInit();
  }
}

class Parent {
  /** Not reported: only Heir.called is called, with no bridge, and a call counts for what it overrides. */
  public void called() {
  }

  /** Reported: overridden, but neither it nor its overrider is called. */
  public void notCalled() {
  }
}

class Heir extends Parent {
  @Override
  public void called() {
  }

  @Override
  public void notCalled() {
  }
}

interface StaticFoo {
  /** Not reported: resolve stops here for Both.foo(), which runs DefaultFoo.foo. */
  static void foo() {
  }
}

interface DefaultFoo {
  /** Not reported: new Both().foo() runs it. */
  default void foo() {
  }
}

class Both implements StaticFoo, DefaultFoo {
}

/** Rule: a superclass method that the subclass overrides itself is no inherited implementation of Gate. */
interface Gate {
  void open();

  void close();
}

class Root {
  /** Reported: Leaf overrides it itself while implementing Gate. */
  public void open() {
  }

  /** Reported: Leaf overrides it itself, with public access, while implementing Gate. */
  protected void close() {
  }
}

class Leaf extends Root implements Gate {
  @Override
  public void open() {
  }

  @Override
  public void close() {
  }
}
