package cases;

import java.util.function.Function;

class TypedLambda {

  Function<Integer, Integer> run() {
    return (Integer x) -> {
      x = x + 1;
      return x;
    };
  }
}
