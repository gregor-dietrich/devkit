package cases;

import jakarta.validation.constraints.Size;
import java.util.function.Function;

class AnnotatedTypeArgumentReference {

  Function<String, Object> lookup = System::<@Size(max = 1) Object>getLogger;
}
