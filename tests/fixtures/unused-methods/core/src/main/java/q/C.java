package q;

import p.B;

/** Another package than A: m overrides B.m, pm overrides nothing. */
public class C extends B {
  @Override
  public void m() {
  }

  /** Reported: A.pm is package-private in p, so this one overrides nothing. */
  public void pm() {
  }
}
