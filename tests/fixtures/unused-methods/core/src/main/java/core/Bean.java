package core;

import jakarta.inject.Inject;
import lib.Invisible;
import lib.Marker;
import lib.Nullable;
import org.eclipse.microprofile.config.inject.ConfigProperty;

/** Rules: accessors of a field with an annotation that counts. */
public class Bean {
  @Inject
  private String injected;
  @ConfigProperty
  private String configured;
  @Nullable
  private String nick;
  @Marker
  private String name;
  @Marker
  private String item;
  @Marker
  private boolean isActive;
  @Invisible
  private String hidden;

  /** Reported: Inject is neutral on a field. */
  public String getInjected() {
    return injected;
  }

  /** Reported: ConfigProperty is neutral on a field. */
  public String getConfigured() {
    return configured;
  }

  /** Reported: Nullable is neutral. */
  public String getNick() {
    return nick;
  }

  /** Not reported: field name. */
  public String getName() {
    return name;
  }

  /** Not reported: field name, a setter with one parameter. */
  public void setName(final String value) {
    name = value;
  }

  /** Reported: not an accessor, a setter has one parameter. */
  public void setName(final String value, final String other) {
    name = value + other;
  }

  /** Reported: not an accessor, no get/is/set prefix. */
  public String name() {
    return name;
  }

  /** Not reported. */
  public String getItem() {
    return item;
  }

  /** Reported: an indexed getter has a parameter. */
  public String getItem(final int index) {
    return item + index;
  }

  /** Not reported: the field's leading is is ignored, so is the method's. */
  public boolean isActive() {
    return isActive;
  }

  /** Not reported: setActive for the field isActive. */
  public void setActive(final boolean value) {
    isActive = value;
  }

  /** Not reported: a field with a retention CLASS annotation. */
  public String getHidden() {
    return hidden;
  }

  /** Reported: no field of that name. */
  public String getOther() {
    return null;
  }
}
