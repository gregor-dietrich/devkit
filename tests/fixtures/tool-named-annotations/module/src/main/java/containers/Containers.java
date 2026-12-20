package containers;

import dep.GeneratedValue;
import dep.Initializer;
import dep.MySuppressWarnings;
import dep.NullUnmarked;
import edu.umd.cs.findbugs.annotations.SuppressFBWarnings;
import rep.Repeatables.Bulk;
import rep.Repeatables.Cov;
import rep.Repeatables.Fb;
import rep.Repeatables.Gen;
import rep.Repeatables.Init;
import rep.Repeatables.Lg;
import rep.Repeatables.MyIn;
import rep.Repeatables.MyUn;
import rep.Repeatables.Plain;
import rep.Repeatables.Unmark;
import rep.Odd;
import rep.Sources;

/**
 * Reported: SpotBugs, NullAway and JaCoCo on the containers javac writes for annotations repeated on a place, one
 * case per tool and place. The tool is the one the container's name says: BulkSuppressWarnings and
 * BulkSuppressFBWarnings are SpotBugs', NullUnmarked and Initializer NullAway's, CoverageGenerated JaCoCo's. A SpotBugs
 * or NullAway container is reported on every place read, whether or not the tool reads that name there.
 */
@Bulk("a")
@Bulk("b")
public class Containers {
  /** Reported: NullAway on a nested class. */
  @Unmark("a")
  @Unmark("b")
  static class Unmarked {
  }

  /** Reported: JaCoCo on a nested class. */
  @Cov("a")
  @Cov("b")
  static class Covered {
  }

  /** Reported: the SpotBugs container on a field. */
  @Fb("a")
  @Fb("b")
  int spotField;

  /** Reported: the NullAway container Initializer on a field, where NullAway does not read it. */
  @Init("a")
  @Init("b")
  int nullAwayField;

  /** Not reported: JaCoCo reads a container named Generated on a class or a method only. */
  @Cov("a")
  @Cov("b")
  int coveredField;

  /** Reported: the SpotBugs container on a constructor. */
  @Fb("a")
  @Fb("b")
  Containers(final int n) {
  }

  /** Reported: the NullAway container Initializer on a constructor, where NullAway does not read it. */
  @Init("a")
  @Init("b")
  Containers(final long n) {
  }

  /** Reported: JaCoCo on a constructor. */
  @Cov("a")
  @Cov("b")
  Containers(final short n) {
  }

  /** Reported: SpotBugs on a method. */
  @Bulk("a")
  @Bulk("b")
  void spotMethod() {
  }

  /** Reported: NullAway on a method. */
  @Unmark("a")
  @Unmark("b")
  void nullAwayMethod() {
  }

  /** Reported: JaCoCo on a method. */
  @Cov("a")
  @Cov("b")
  void coveredMethod() {
  }

  /**
   * Reported: the SpotBugs and the NullAway container on a parameter each, SpotBugs once for two parameters, whether or
   * not the tool reads them there. Not reported: JaCoCo, on a class or a method only.
   */
  void parameters(@Fb("a") @Fb("b") final int a, @Unmark("a") @Unmark("b") final int b,
      @Cov("a") @Cov("b") final int c, @Fb("a") @Fb("b") final int d) {
  }

  /** Reported: JaCoCo on a method, a container whose name has Generated at its start. */
  @Gen("a")
  @Gen("b")
  void generatedMethod() {
  }

  /** Reported: SpotBugs, the annotation's own name ends in SuppressWarnings; it is no container. */
  @MySuppressWarnings
  void mine() {
  }

  /** Not reported: a repeated annotation used once is written as itself, named Bulk. */
  @Bulk("a")
  void once() {
  }

  /** Not reported: the container's name, Plains, matches no tool. */
  @Plain("a")
  @Plain("b")
  void neutral() {
  }

  /** Not reported: named NullUnmarked, but its annotations are not the element value. */
  @Odd.NullUnmarked(items = @Plain("a"))
  void odd() {
  }

  /** Not reported: a SOURCE retention container named NullUnmarked is in no class file. */
  @Sources.Unmark
  @Sources.Unmark
  void sourceOnly() {
  }

  /** Not reported: java.lang's SuppressWarnings has SOURCE retention. */
  @SuppressWarnings("unchecked")
  void javaLang() {
  }

  /** Not reported: SpotBugs' own annotation, which is no container. */
  @SuppressFBWarnings("EI_EXPOSE_REP")
  void spotBugsOwn() {
  }

  /** Not reported: Generated in the name, but no container; Checkstyle reads it in the source. */
  @GeneratedValue
  int getId() {
    return 0;
  }

  /** Not reported: named NullUnmarked, but its value holds strings, so it is no container. */
  @NullUnmarked({"a"})
  void direct() {
  }

  /** Not reported: a direct annotation named Initializer is no container, and Checkstyle reads it in the source. */
  @Initializer
  void directInitializer() {
  }

  /** Not reported: the container's name has SuppressWarnings in the middle only. */
  @Lg("a")
  @Lg("b")
  void logged() {
  }

  /** Not reported: the container's name only ends in NullUnmarked. */
  @MyUn("a")
  @MyUn("b")
  void myUnmarked() {
  }

  /** Not reported: the container's name only ends in Initializer. */
  @MyIn("a")
  @MyIn("b")
  void myInitializer() {
  }
}
