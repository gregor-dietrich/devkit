package cases;

import java.util.function.Function;

class TestLambda {

  Function<Integer, Integer> run() {
    return x -> {
      x = x + 1;
      return x;
    };
  }
}
