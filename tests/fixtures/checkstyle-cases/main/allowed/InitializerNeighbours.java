package cases;

/**
 * Names next to @Initializer and @NullUnmarked, which NullAway honours: CDI's Initialized and the
 * like.
 */
class InitializerNeighbours {

  @interface Initialized {}

  @interface MyInitializer {}

  @interface InitializerScope {}

  @interface NullUnmarkedScope {}

  @interface MyNullUnmarked {}

  @Initialized
  @MyInitializer
  @InitializerScope
  @NullUnmarkedScope
  @MyNullUnmarked
  void start() {}
}
