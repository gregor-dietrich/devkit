package cases;

import java.lang.annotation.Repeatable;

@interface NullUnmarked {

  Marker[] value();

  @Repeatable(NullUnmarked.class)
  @interface Marker {}
}
