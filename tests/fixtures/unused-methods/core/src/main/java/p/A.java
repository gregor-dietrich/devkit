package p;

/** Rules: package-private methods are overridden only within their package. */
public class A {
  /** Not reported: B.m overrides it; calling q.C.m reaches it through B.m, which overrides it too. */
  void m() {
  }

  /** Not reported: callsPm calls it. */
  void pm() {
  }

  /** Not reported: called from core.Dispatch. */
  public void callsPm() {
    pm();
  }
}
