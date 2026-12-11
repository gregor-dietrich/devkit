package cases;

import jakarta.validation.constraints.Size;
import java.util.function.Consumer;

class AnnotatedPrintStackTraceReference {

  Consumer<Throwable> print = Throwable::<@Size(max = 1) Object>printStackTrace;
}
