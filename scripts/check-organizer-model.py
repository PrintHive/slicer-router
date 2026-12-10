"""Run a bounded organizer model and require a counterexample for each mutant.

Requires Python 3 and Java 11+. Set TLA2TOOLS_JAR to use an offline copy.
"""

import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
VERSION = "1.7.4"
JAR_URL = f"https://github.com/tlaplus/tlaplus/releases/download/v{VERSION}/tla2tools.jar"
JAR_BYTES = 2_274_532
JAR_SHA256 = "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"


def checker(directory):
    supplied = os.environ.get("TLA2TOOLS_JAR")
    jar = Path(supplied).resolve() if supplied else directory / "tla2tools.jar"
    with (jar.open("rb") if supplied else urlopen(JAR_URL, timeout=60)) as source:
        data = source.read(JAR_BYTES + 1)
    if len(data) != JAR_BYTES or hashlib.sha256(data).hexdigest() != JAR_SHA256:
        raise ValueError(f"Expected the official TLA+ tools {VERSION} jar: {jar}")
    if not supplied:
        jar.write_bytes(data)
    return jar


def run_config(java, jar, module, config, work, traces):
    mutant = config.name.startswith("Mutant")
    expected = re.findall(r"^\\\* EXPECT: (\w+)\s*$", config.read_text(), re.MULTILINE)
    if len(expected) != int(mutant):
        raise ValueError(f"Incorrect EXPECT annotation in {config}")
    result = subprocess.run(
        [java, "-XX:+UseParallelGC", f"-Djava.io.tmpdir={work}", "-cp", str(jar), "tlc2.TLC", "-workers", "1",
         "-metadir", str(work / config.stem), "-config", str(config), str(module)],
        cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    output = result.stdout
    if mutant:
        passed = (result.returncode == 12
                  and f"Error: Invariant {expected[0]} is violated." in output
                  and "State 1:" in output)
    else:
        passed = result.returncode == 0 and "Model checking completed. No error has been found." in output
    if not passed:
        sys.exit(f"{module.stem}/{config.name} failed (TLC {result.returncode})\n{output}")
    stats = next((line for line in output.splitlines() if "distinct states found" in line), "")
    print(f"{module.stem}/{config.name}: {expected[0] + ' counterexample' if mutant else 'passed'}; {stats}", flush=True)
    if mutant and traces:
        print(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", choices=["lifecycle", "moves"])
    parser.add_argument("--traces", action="store_true", help="print complete mutant counterexamples")
    args = parser.parse_args()
    skill = ROOT / ".agents" / "skills" / f"verify-download-organizer-{args.model}"
    module = skill / f"{args.model.capitalize()}.tla"
    mutants = sorted(skill.glob("Mutant*.cfg"))
    if not mutants:
        sys.exit(f"Missing negative controls in {skill}")
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        jar = checker(work)
        java = os.environ.get("JAVA", "java")
        for config in [skill / "Good.cfg", *mutants]:
            run_config(java, jar, module, config, work, args.traces)


if __name__ == "__main__":
    main()
