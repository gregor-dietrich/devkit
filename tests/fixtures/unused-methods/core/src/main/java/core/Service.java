package core;

import java.util.Map;
import lib.Marker;

/** Rules: calls across modules, lambdas, method references, chains, recursion, private methods. */
public class Service {
  /** Called from the app module: not reported. */
  public void crossModule() {
  }

  /** Rule: reported, a method nobody calls. */
  public void unusedPlain() {
  }

  /** Rule: reported with a nested parameter type and arrays of object. */
  public void unusedArrays(final int[] numbers, final String[][] names, final Map.Entry<String, String> entry) {
  }

  /** Rule: reported with primitive parameters. */
  public int unusedPrimitive(final int a, final long b) {
    return 0;
  }

  /** Rule: a chain of unused methods, all three reported. */
  public void chainHead() {
    chainMiddle();
  }

  public void chainMiddle() {
    chainEnd();
  }

  public void chainEnd() {
  }

  /** Rule: reported, only calls itself. */
  public void recursive() {
    recursive();
  }

  /** Rule: a lambda body in a used method reaches fromReachedLambda, a method reference reaches referenced. */
  public void usesLambda() {
    final Runnable lambda = () -> fromReachedLambda();
    lambda.run();
    final Runnable reference = this::referenced;
    reference.run();
  }

  public void fromReachedLambda() {
  }

  public void referenced() {
  }

  /** Rule: reported, unused; its lambda body is not a starting point, so its callee is reported too. */
  public void unreachedLambdaHost() {
    final Runnable lambda = () -> fromUnreachedLambda();
    lambda.run();
  }

  public void fromUnreachedLambda() {
  }

  /** Rule: a private method with an annotation that counts starts the reachability: calledByPrivateEntry is used. */
  @Marker
  private void privateEntry() {
    calledByPrivateEntry();
  }

  public void calledByPrivateEntry() {
  }

  /** Rule: a private method without one is no starting point: onlyFromPrivate is reported. */
  private void privateUnused() {
    onlyFromPrivate();
  }

  public void onlyFromPrivate() {
  }

  /** Rule: encoded as UTF-8 whatever the locale. */
  public void grüße() {
  }
}
