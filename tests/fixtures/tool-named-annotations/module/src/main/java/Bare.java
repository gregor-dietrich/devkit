import shared.SuppressWarnings;

/**
 * Reported: SpotBugs on a class in the default package, whose single-type import makes the simple name
 * SuppressWarnings mean shared.SuppressWarnings, not java.lang's.
 */
@SuppressWarnings("class")
public class Bare {
}
