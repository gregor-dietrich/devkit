# Corpus of the unmarked-classes program

`tests/run.sh java` compiles this tree and runs
`scripts/java/UnmarkedClasses.java` on its two modules; the program must print
exactly `expected.txt`, whose first column is a module's directory relative to
the scratch copy (the check puts the copy's absolute path in front of it).

- `stub/`: the source of a library jar that stands in for JSpecify's, with
  `org.jspecify.annotations.NullMarked`, and `other.NullMarked`, which NullAway
  does not read.
- `module/`: a module (its sources in `src/main/java`). It sees the stub jar.
- `marked/`: a module whose `module-info` is marked, so it lists nothing. The
  stub jar is on its module path.

The comment of a case says "Listed:" or "Not listed:", with the rule behind
it. To add a case, add it with that comment, run the java part of
`tests/run.sh`, and take the new line from the diff the corpus check prints
into `expected.txt`, which stays sorted.
