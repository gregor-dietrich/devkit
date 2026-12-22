// Helpers shared by the Java programs of this directory that read a Maven project's compiled classes
// (java.lang.classfile): UnusedMethods.java, ToolNamedAnnotations.java and UnmarkedClasses.java. It has no main: the
// source launcher (JEP 458, JDK 22 or later) finds it in the directory of the program it runs and compiles it with that
// program.

import java.io.IOException;
import java.io.UncheckedIOException;
import java.lang.classfile.Annotation;
import java.lang.classfile.AttributedElement;
import java.lang.classfile.Attributes;
import java.lang.classfile.MethodModel;
import java.lang.constant.ClassDesc;
import java.lang.constant.MethodTypeDesc;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileSystemException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.function.Supplier;
import java.util.stream.Collectors;
import java.util.stream.Stream;

final class ClassFiles {
  /** A problem with the input; reported as one ERROR line, without a stack trace. */
  static final class Failure extends RuntimeException {
    private static final long serialVersionUID = 1L;

    Failure(final String message) {
      super(message, null, false, false);
    }
  }

  private ClassFiles() { }

  /**
   * Prints the lines the program computes on stdout, in UTF-8, each ending in a newline. A problem is one "ERROR: ..."
   * line on stderr, nothing on stdout, and exit 1.
   */
  static void print(final Supplier<List<String>> program) throws IOException {
    final List<String> lines;
    try {
      lines = program.get();
    } catch (final Failure | IllegalArgumentException e) {
      System.err.println("ERROR: " + e.getMessage());
      System.exit(1);
      return;
    } catch (final UncheckedIOException e) {
      System.err.println("ERROR: " + e.getCause());
      System.exit(1);
      return;
    }
    final var text = lines.stream().map(line -> line + "\n").collect(Collectors.joining());
    System.out.write(text.getBytes(StandardCharsets.UTF_8));
    System.out.flush();
  }

  /**
   * The .class files under the module's target/classes, sorted; none when it has no such directory. A symbolic link to
   * a directory, target/classes itself or anything below it, is a Failure: the walk does not follow it and SpotBugs
   * does not read through it. A link to a regular file is read as the file.
   */
  static List<Path> classFiles(final Path module) {
    final var classes = module.resolve("target/classes");
    try (var files = Files.isDirectory(classes) ? Files.walk(classes) : Stream.<Path>empty()) {
      return files.peek(ClassFiles::rejectDirectoryLink).filter(f -> f.toString().endsWith(".class")).sorted().toList();
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  private static void rejectDirectoryLink(final Path path) {
    if (Files.isSymbolicLink(path) && Files.isDirectory(path)) {
      throw new Failure(path + " is a symbolic link to a directory, which neither this check nor SpotBugs reads"
          + " through: make it a real directory");
    }
  }

  /** The bytes of a class file; one that cannot be read is a Failure naming it and the reason. */
  static byte[] bytes(final Path file) {
    try {
      return Files.readAllBytes(file);
    } catch (final IOException e) {
      final var missing = e instanceof final FileSystemException f && f.getReason() == null;
      throw new Failure("cannot read the class file " + file + ": "
          + (missing ? "it is missing or not readable" : e.getMessage()));
    }
  }

  static Stream<Annotation> annotations(final AttributedElement e) {
    return Stream.concat(
        e.findAttribute(Attributes.runtimeVisibleAnnotations()).stream().flatMap(a -> a.annotations().stream()),
        e.findAttribute(Attributes.runtimeInvisibleAnnotations()).stream().flatMap(a -> a.annotations().stream()));
  }

  static Stream<Annotation> parameterAnnotations(final MethodModel m) {
    return Stream.concat(
        m.findAttribute(Attributes.runtimeVisibleParameterAnnotations()).stream()
            .flatMap(a -> a.parameterAnnotations().stream()),
        m.findAttribute(Attributes.runtimeInvisibleParameterAnnotations()).stream()
            .flatMap(a -> a.parameterAnnotations().stream()))
        .flatMap(List::stream);
  }

  static String simpleName(final Annotation annotation) {
    final var name = internalName(annotation.classSymbol());
    return name.substring(Math.max(name.lastIndexOf('/'), name.lastIndexOf('$')) + 1);
  }

  static String internalName(final ClassDesc d) {
    final var descriptor = d.descriptorString();
    return d.isArray() ? descriptor : descriptor.substring(1, descriptor.length() - 1);
  }

  static String dotted(final String internalName) {
    return internalName.replace('/', '.');
  }

  private static String typeName(final ClassDesc d) {
    return d.isArray() ? typeName(d.componentType()) + "[]"
        : d.isPrimitive() ? d.displayName() : dotted(internalName(d));
  }

  /** pkg.Class$Nested#method(java.lang.String,int[]) from the internal owner name, the name and the descriptor. */
  static String format(final String owner, final String name, final String descriptor) {
    final var params = MethodTypeDesc.ofDescriptor(descriptor).parameterList().stream().map(ClassFiles::typeName)
        .collect(Collectors.joining(","));
    return dotted(owner) + "#" + name + "(" + params + ")";
  }
}
