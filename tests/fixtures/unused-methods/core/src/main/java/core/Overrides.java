package core;

import lib.LibBase;
import lib.Listener;

/** Rules: overrides, also through bridges, calls counting for overridden methods, Base/Sub/I. */
public class Overrides {
  /** Not reported: called from the app module. */
  public void exercise() {
    final Contract contract = new Impl();
    contract.run();
    final Named named = new Sub();
    named.inherited();
    new Sub().throughSub();
    new UserRepo().save("x");
    new Dispatch().exercise();
  }
}

interface Contract {
  void run();
}

/** Overrides of a project interface, a library interface, JDK types (through a bridge too). */
class Impl implements Contract, Comparable<Impl>, Listener {
  @Override
  public void run() {
  }

  /** Reported: the name matches, the parameters do not. */
  public void run(final int times) {
  }

  /** Not reported: overrides Comparable.compareTo(Object) through its bridge. */
  @Override
  public int compareTo(final Impl other) {
    return 0;
  }

  @Override
  public String toString() {
    return "";
  }

  @Override
  public void onEvent(final String event) {
  }
}

/** Overrides of a library class. */
class LibChild extends LibBase {
  @Override
  public void hook() {
  }

  /** Reported: another parameter list than the library's hook(). */
  public void hook(final int times) {
  }
}

/** Base/Sub/I: Base.inherited implements Named for Sub, Base.other does not. */
interface Named {
  void inherited();
}

class Base {
  public void inherited() {
  }

  public void other() {
  }

  /** Not reported: called with Sub as the owner, which the program resolves up to Base. */
  public void throughSub() {
  }
}

class Sub extends Base implements Named {
}

/**
 * Bridges: Overrides.exercise calls UserRepo.save, which counts for Repo.save. Nothing calls find, but the bridge of
 * UserRepo.find starts the reachability and calls it, which counts for Repo.find: a known limit.
 */
interface Repo<T> {
  void save(T value);

  T find(T value);
}

class UserRepo implements Repo<String> {
  @Override
  public void save(final String value) {
  }

  @Override
  public String find(final String value) {
    return value;
  }
}
