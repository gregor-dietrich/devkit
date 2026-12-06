package cases;

/**
 * Mentions @SuppressWarnings("NullAway"), "NullAway.Init", "all" and "PMD" only in text.
 */
class SuppressionMentioned {

  // @SuppressWarnings("NullAway") and @SuppressWarnings("NullAway.Init") are banned.
  // @SuppressWarnings("all") and @SuppressWarnings("PMD") too.
  // @SuppressFBWarnings without a bug type, @NullUnmarked, @interface Nullable, @interface MyGenerated
  int count;
}
