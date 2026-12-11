package cases;

import java.util.List;

class IoTypeArgumentReference {

  void run(final String id) {
    List.of(id).forEach(IO::<Object>println);
  }
}
