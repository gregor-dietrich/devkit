// Lists the annotations in a Maven project's compiled classes that a gate tool honours as a suppression because of the
// annotation's name.
//
// Usage: java ToolNamedAnnotations.java MODULE_DIR...   (absolute module directories; JDK 24 or later)
//
// It reads every class file under each module's target/classes except module-info.class, only parsing bytes
// (java.lang.classfile), and prints one finding per line on stdout, sorted, in UTF-8:
// TOOL TAB PLACE TAB ANNOTATION TAB REPEATED. The annotation and the repeated one are dotted binary names
// (dep.Base$SuppressWarnings); REPEATED is empty when the annotation is no container. PLACE is "class a.B",
// "package a", "field a.B#f", "method a.B#c(int)" (a constructor is a.B#<init>(int)), "parameter of method
// a.B#c(int)" or "record component a.B#x". Exit 0 with or without findings; a module without target/classes adds
// nothing. A class file, or a name, descriptor or annotation in it, that cannot be read, or a symbolic link to a
// directory at target/classes or below it, prints "ERROR: ..." on stderr, nothing on stdout, and exits 1.
//
// The simple name of an annotation is its binary name after the last / or $. A container is an annotation whose
// element value is an array holding an annotation: javac writes it for an annotation repeated on one place, and the
// first annotation held is the repeated one. The rule, the first match winning, on runtime-visible and
// runtime-invisible annotations (not type annotations):
//   SpotBugs: a simple name ending in SuppressWarnings, container or not; a container ending in SuppressFBWarnings; a
//             direct *SuppressFBWarnings whose element value is no array (SpotBugs 4.10.5 expects an array, finds
//             none and suppresses every finding, while Checkstyle sees a plain bug type in the source).
//   NullAway: a container named NullUnmarked or Initializer.
//   JaCoCo:   a container whose name contains Generated, on a class or a method only.
// SpotBugs and NullAway names count on every place read, also where the tool does not read that name (an Initializer
// container counts for NullAway on a method only, a NullUnmarked one on a class, method, constructor or package), as
// the Checkstyle bans do, so that a tool upgrade cannot open a gap. The names are those of
// MatchXpath.ToolNamedAnnotation in java/config/checkstyle.xml: a change to one list changes the other.
// A bridge method is skipped: javac copies the annotations of the method it calls onto it, a project's own is reported
// where it stands, and a dependency's leaves nothing in the source to remove (docs/contract.md, "Tool-named
// annotations", records that as accepted).
//
// Not seen: an annotation of SOURCE retention is in no class file (java.lang.SuppressWarnings never is, and a SOURCE
// container NullAway honours is not). Not reported: a direct *SuppressFBWarnings with an array or no value,
// *Generated*, NullUnmarked or Initializer. Checkstyle reads that name in the source (java/config/checkstyle.xml), and
// a second report would break its documented exemption for a @GeneratedValue on a getter. In generated code, which
// Checkstyle may not read, it would fail every class Lombok writes lombok.Generated into. module-info.class is not
// read: an annotation on a module declaration silences nothing in the module's classes (measured, #329).
//
// Rejected alternative. A PMD rule on the resolved type: it sees no container and a project can suppress it from its
// source.

import java.io.IOException;
import java.lang.classfile.Annotation;
import java.lang.classfile.AnnotationValue;
import java.lang.classfile.AttributedElement;
import java.lang.classfile.Attributes;
import java.lang.classfile.ClassFile;
import java.lang.reflect.AccessFlag;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.stream.Stream;

public final class ToolNamedAnnotations {
  private ToolNamedAnnotations() { }

  public static void main(final String[] args) throws IOException {
    ClassFiles.print(() -> Stream.of(args).map(Path::of).flatMap(m -> ClassFiles.classFiles(m).stream())
        .filter(f -> !f.getFileName().toString().equals("module-info.class")).flatMap(f -> read(f).stream())
        .distinct().sorted().toList());
  }

  private static List<String> read(final Path file) {
    try {
      final var c = ClassFile.of().parse(ClassFiles.bytes(file));
      final var out = new ArrayList<String>();
      final var owner = ClassFiles.internalName(c.thisClass().asSymbol());
      if (owner.endsWith("package-info")) {
        report(out, "package " + ClassFiles.dotted(owner.substring(0, Math.max(0, owner.lastIndexOf('/')))), false, c);
        return out;
      }
      final var self = ClassFiles.dotted(owner);
      report(out, "class " + self, true, c);
      c.fields().forEach(f -> report(out, "field " + self + "#" + f.fieldName().stringValue(), false, f));
      c.findAttribute(Attributes.record()).ifPresent(r -> r.components()
          .forEach(x -> report(out, "record component " + self + "#" + x.name().stringValue(), false, x)));
      for (final var m : c.methods()) {
        if (m.flags().has(AccessFlag.BRIDGE)) {
          continue;
        }
        final var place = "method "
            + ClassFiles.format(owner, m.methodName().stringValue(), m.methodType().stringValue());
        report(out, place, true, m);
        report(out, "parameter of " + place, false, ClassFiles.parameterAnnotations(m));
      }
      return out;
    } catch (final IllegalArgumentException e) {
      throw new ClassFiles.Failure("cannot read the class file " + file + ": " + e.getMessage());
    }
  }

  private static void report(final List<String> out, final String place, final boolean classOrMethod,
      final AttributedElement element) {
    report(out, place, classOrMethod, ClassFiles.annotations(element));
  }

  private static void report(final List<String> out, final String place, final boolean classOrMethod,
      final Stream<Annotation> annotations) {
    annotations.forEach(a -> {
      final var name = ClassFiles.simpleName(a);
      final var value = a.elements().stream().filter(e -> e.name().equalsString("value")).map(e -> e.value())
          .findFirst();
      final var repeated = repeated(value);
      final var container = repeated.isPresent();
      final var scalar = value.filter(v -> !(v instanceof AnnotationValue.OfArray)).isPresent();
      final var tool = name.endsWith("SuppressWarnings") || name.endsWith("SuppressFBWarnings") && (container || scalar)
          ? "SpotBugs"
          : container && (name.equals("NullUnmarked") || name.equals("Initializer")) ? "NullAway"
          : container && classOrMethod && name.contains("Generated") ? "JaCoCo" : null;
      if (tool != null) {
        out.add(String.join("\t", tool, place, ClassFiles.dotted(ClassFiles.internalName(a.classSymbol())),
            repeated.map(r -> ClassFiles.dotted(ClassFiles.internalName(r.classSymbol()))).orElse("")));
      }
    });
  }

  /** The first annotation held by the array element value of a container; empty when the value is no container's. */
  private static Optional<Annotation> repeated(final Optional<AnnotationValue> value) {
    return value.stream().filter(AnnotationValue.OfArray.class::isInstance)
        .flatMap(v -> ((AnnotationValue.OfArray) v).values().stream())
        .filter(AnnotationValue.OfAnnotation.class::isInstance)
        .map(v -> ((AnnotationValue.OfAnnotation) v).annotation())
        .findFirst();
  }
}
