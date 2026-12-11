package cases;

import java.util.List;
import java.util.function.Function;

class NestedTypeArgumentReference {

  Function<String, Object> lookup = System::<List<String>>getLogger;
}
