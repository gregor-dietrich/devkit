package cases;

import java.util.function.Function;

class SpaceAfterMethodReference {

  Function<String, Object> lookup = System:: getLogger;
}
