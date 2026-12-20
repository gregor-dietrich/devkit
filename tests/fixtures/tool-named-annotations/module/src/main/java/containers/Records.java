package containers;

import rep.Repeatables.Comp;
import rep.Repeatables.CompGen;
import rep.Repeatables.Unmark;

/**
 * Reported: NullAway on the record, the container NullUnmarked, and SpotBugs on its component x, the container
 * CompSuppressWarnings, which javac copies to no field, accessor or parameter. Not reported: the container
 * CompGenerated on the component y, JaCoCo reading a Generated name on a class or a method only.
 */
@Unmark("a")
@Unmark("b")
public record Records(@Comp("a") @Comp("b") int x, @CompGen("a") @CompGen("b") int y) {
}
