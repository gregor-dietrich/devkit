package core;

import shadow.Shadowed;

/** Rule: the project's Shadowed has no hook(), so this one overrides nothing and is reported. */
public class Child extends Shadowed {
  public void hook() {
  }
}
