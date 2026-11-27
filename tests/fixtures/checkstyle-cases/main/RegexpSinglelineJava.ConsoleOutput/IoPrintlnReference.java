package cases;

import java.util.List;

class IoPrintlnReference {

  void run(final String id) {
    List.of(id).forEach(IO::println);
  }
}
