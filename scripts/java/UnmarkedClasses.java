// Lists the top-level classes compiled in a Maven project that no JSpecify @NullMarked covers.
//
// Usage: java UnmarkedClasses.java MODULE_DIR...   (absolute module directories; JDK 24 or later)
//
// NullAway checks a class only when its package is one of the annotated packages or a JSpecify @NullMarked covers it.
// The program lists, per module, the top-level compiled classes that no mark covers, and the caller compares them with
// the packages. It knows no package list and no policy.
//
// It reads every class file under each module's target/classes, only parsing bytes (java.lang.classfile), and prints
// one class per line on stdout, sorted, in UTF-8: MODULE_DIR TAB CLASS. MODULE_DIR is the argument as given, CLASS the
// dotted binary name. Exit 0 with or without lines; a module without target/classes adds nothing. A class file, or a
// name or annotation in it, that cannot be read, or a symbolic link to a directory at target/classes or below it,
// prints "ERROR: ..." on stderr, nothing on stdout, and exits 1.
//
// A class is top-level when its InnerClasses attribute has no entry for the class itself: member, local and anonymous
// classes have one, and a $ in a name says nothing. package-info and module-info are not listed. A mark covers a class
// when it is on the class, on the module's package-info for its package (not for a subpackage) or on the module's
// module-info (every class of the module). One on a method or on a nested class does not cover the outer class.

import java.io.IOException;
import java.lang.classfile.Attributes;
import java.lang.classfile.ClassFile;
import java.nio.file.Path;
import java.util.stream.Collectors;
import java.util.stream.Stream;

public final class UnmarkedClasses {
  private record Compiled(String name, boolean topLevel, boolean marked) { }

  private UnmarkedClasses() { }

  public static void main(final String[] args) throws IOException {
    ClassFiles.print(() -> Stream.of(args).flatMap(UnmarkedClasses::unmarked).distinct().sorted().toList());
  }

  private static Stream<String> unmarked(final String module) {
    final var classes = ClassFiles.classFiles(Path.of(module)).stream().map(UnmarkedClasses::read).toList();
    final var marked = classes.stream().filter(Compiled::marked).map(Compiled::name).collect(Collectors.toSet());
    return marked.contains("module-info") ? Stream.empty() : classes.stream()
        .filter(c -> c.topLevel() && !c.marked() && !c.name().endsWith("-info")
            && !marked.contains(c.name().substring(0, c.name().lastIndexOf('/') + 1) + "package-info"))
        .map(c -> module + "\t" + ClassFiles.dotted(c.name()));
  }

  private static Compiled read(final Path file) {
    try {
      final var c = ClassFile.of().parse(ClassFiles.bytes(file));
      final var self = c.thisClass().asSymbol();
      return new Compiled(ClassFiles.internalName(self),
          c.findAttribute(Attributes.innerClasses()).stream().flatMap(a -> a.classes().stream())
              .noneMatch(i -> i.innerClass().asSymbol().equals(self)),
          ClassFiles.annotations(c).anyMatch(
              a -> ClassFiles.internalName(a.classSymbol()).equals("org/jspecify/annotations/NullMarked")));
    } catch (final IllegalArgumentException e) {
      throw new ClassFiles.Failure("cannot read the class file " + file + ": " + e.getMessage());
    }
  }
}
