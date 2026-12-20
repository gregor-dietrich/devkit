/** Reported: SpotBugs on a package, the container of a repeated annotation named Bulk. */
@Bulk("a")
@Bulk("b")
package containers;

import rep.Repeatables.Bulk;
