package core;

import edu.umd.cs.findbugs.annotations.SuppressFBWarnings;
import jakarta.enterprise.event.Observes;
import jakarta.enterprise.event.ObservesAsync;
import jakarta.enterprise.inject.Disposes;
import jakarta.inject.Inject;
import jakarta.transaction.Transactional;
import lib.Invisible;
import lib.JsonIgnore;
import lib.Marker;
import lib.NonNull;
import lib.Nonnull;
import lib.Nullable;

/** Rules: entry points by annotation and by parameter annotation. */
public class Annotations {
  /** Not reported: a library annotation counts. */
  @Marker
  public void libraryAnnotated() {
  }

  /** Not reported: a library annotation of retention CLASS counts. */
  @Invisible
  public void invisibleAnnotated() {
  }

  /** Not reported: Inject counts on a method (it is neutral on a field only). */
  @Inject
  public void injectedMethod() {
  }

  /** Reported: Nullable is neutral. */
  @Nullable
  public String onlyNullable() {
    return null;
  }

  /** Reported: Nonnull is neutral. */
  @Nonnull
  public String onlyNonnull() {
    return "";
  }

  /** Reported: NonNull is neutral. */
  @NonNull
  public String onlyNonNull() {
    return "";
  }

  /** Reported: JsonIgnore is neutral. */
  @JsonIgnore
  public void onlyJsonIgnore() {
  }

  /** Reported: an annotation of java.lang is neutral. */
  @Deprecated
  public void onlyDeprecated() {
  }

  /** Reported: SuppressFBWarnings is neutral. */
  @SuppressFBWarnings("UPM")
  public void onlySuppressed() {
  }

  /** Reported: Transactional is neutral. */
  @Transactional
  public void onlyTransactional() {
  }

  /** Reported: an annotation the project itself declares is neutral. */
  @Project("x")
  public void onlyProjectAnnotation() {
  }

  /** Not reported: an Observes parameter. */
  public void observer(@Observes final String event) {
  }

  /** Not reported: an ObservesAsync parameter. */
  public void asyncObserver(@ObservesAsync final String event) {
  }

  /** Not reported: a Disposes parameter. */
  public void disposer(@Disposes final String value) {
  }

  /** Reported: another library annotation on a parameter does not count. */
  public void markedParameter(@Marker final String value) {
  }

  /** Reported: no annotation. */
  public void plainParameter(final String value) {
  }
}
