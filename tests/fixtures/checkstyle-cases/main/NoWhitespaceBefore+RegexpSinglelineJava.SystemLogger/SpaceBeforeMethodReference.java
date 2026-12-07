package cases;

import java.util.function.Function;

class SpaceBeforeMethodReference {

  Function<String, Object> lookup = System ::getLogger;
}
