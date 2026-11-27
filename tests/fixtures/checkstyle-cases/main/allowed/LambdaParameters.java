package cases;

import java.util.function.BiFunction;
import java.util.function.Function;

class LambdaParameters {

  final Function<Integer, Integer> untyped = x -> x + 1;
  final BiFunction<Integer, Integer, Integer> typed = (Integer a, Integer b) -> a + b;
}
