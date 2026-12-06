package cases;

import java.util.function.Function;

class MethodReference {

  Function<String, Object> lookup = System::getLogger;
}
