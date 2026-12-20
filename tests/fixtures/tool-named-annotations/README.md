# Corpus of the tool-named-annotations check

`tests/run.sh java` compiles this tree and runs
`scripts/java/ToolNamedAnnotations.java` on it; the program must print exactly
`expected.txt`.

- `stub/`: the sources of a library jar: annotations named like a gate tool's
  own, nested in a class and an interface the module extends, in a package
  the module also declares classes in, and repeatable ones whose containers
  carry a tool's name; three named exactly `SuppressFBWarnings`, with a
  `String` value, an array value and a defaulted one; and a class whose
  annotated method a module class inherits through a bridge.
- `module/`: a module (its sources in `src/main/java`). It sees the stub jar.
- `module/module-info.java`: compiled apart, against the stub jar as a module
  path entry; its class file is skipped.

The comment of a case says "Reported:" or "Not reported:", with the rule
behind it. To add a case, add it with that comment, run the java part of
`tests/run.sh`, and take the new line from the diff the corpus check prints
into `expected.txt`, which stays sorted. A case that needs a project of its
own goes into `tests/run.sh`, beside `tool_named_edges`.
