package core;

import lib.Marker;

/** Rules: accessors of an annotated field, by the field's name. */
public class Accessors {
  @Marker
  private int xAxis;
  @Marker
  private String name;

  /** Not reported: field xAxis, the first letter of the property is not upper case. */
  public int getxAxis() {
    return xAxis;
  }

  /** Not reported: field xAxis. */
  public void setxAxis(final int value) {
    xAxis = value;
  }

  /** Reported: a static method is no accessor of the field name. */
  public static String getName() {
    return "";
  }
}
