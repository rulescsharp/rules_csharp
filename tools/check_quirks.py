"""Keeps package and SDK special cases in csharp/private/quirks.bzl.

Fails when rule logic has a string that is a package, assembly, SDK or framework name, like "xunit.v3.core.dll" or
"Microsoft.NET.Sdk.Web", or when a row of the table names a test that tests/analysis/BUILD.bazel lacks. Doc strings
and source templates hold such names inside longer text and pass.
"""

import ast
import glob
import io
import os
import re
import sys
import tokenize

NAME = re.compile(r"^(microsoft|system|mstest|xunit|nunit|coverlet|grpc|google)\.[\w.]*$", re.IGNORECASE)
TABLE = "csharp/private/quirks.bzl"
TESTS = "tests/analysis/BUILD.bazel"

# sdk_versions.bzl is the generated list of SDK downloads.
SKIP = {TABLE, "csharp/private/sdk_versions.bzl"}


def names_in_logic():
    for path in sorted(glob.glob("csharp/private/*.bzl")):
        if path in SKIP:
            continue
        with open(path, encoding="utf-8") as f:
            source = f.read()
        for tok in tokenize.generate_tokens(io.StringIO(source).readline):
            if tok.type == tokenize.STRING and not tok.string.endswith('"""'):
                if NAME.match(ast.literal_eval(tok.string)):
                    yield "{}:{}: {} belongs in {}".format(path, tok.start[0], tok.string, TABLE)


def missing_tests():
    with open(TABLE, encoding="utf-8") as f:
        table = f.read()
    with open(TESTS, encoding="utf-8") as f:
        tests = set(re.findall(r'^    name = "(\w+)",$', f.read(), re.MULTILINE))
    for test in re.findall(r'\btest = "(\w+)"', table):
        if test not in tests:
            yield "{}: names test {}, which {} lacks".format(TABLE, test, TESTS)


def main():
    os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    problems = list(names_in_logic()) + list(missing_tests())
    for problem in problems:
        print(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
