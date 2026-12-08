#!/usr/bin/env python3
"""Compile the Vala sources for Meson's parla-cli target with CFabric."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile


def vala_command(compiler, flags, groups, output):
    sources = []
    bindings = []
    options = {}
    for group in groups:
        for path in map(Path, group["sources"] + group["generated_sources"]):
            if path.suffix == ".vala":
                sources.append(path)
            elif path.suffix == ".vapi":
                bindings.append(path)
        parameters = group["parameters"]
        for index, option in enumerate(parameters):
            if option == "--pkg":
                options["--pkg=" + parameters[index + 1]] = None
            elif option.startswith("--define="):
                options["-D" + option.split("=", 1)[1]] = None

    for binding in bindings:
        options[f"--vapidir={binding.parent}"] = None
        options[f"--pkg={binding.stem}"] = None

    headers = [Path("src"), *(binding.parent for binding in bindings)]
    return [compiler, "--lang=vala", "--grow-buffers", *options,
            *(f"-I{directory}" for directory in dict.fromkeys(headers)),
            *flags, "-c", "-o", output, *sources]


def build_cli(build_dir, compiler, flags):
    info = build_dir / "meson-info" / "intro-targets.json"
    targets = json.loads(info.read_text(encoding="utf-8"))
    cli = next(target for target in targets if target["name"] == "parla-cli")
    linker = next(group for group in cli["target_sources"] if "linker" in group)

    # Replace the project's archives with a single Vala object and the
    # hand-written native objects. Keep Meson's external library flags.
    archives = {Path(target["filename"][0]): target for target in targets
                if target["type"] == "static library"}
    project_targets = {cli["id"]: cli}
    link_flags = []
    for flag in linker["parameters"]:
        library = archives.get(build_dir / flag)
        if library is not None:
            project_targets[library["id"]] = library
        else:
            link_flags.append(flag)

    groups = [group for target in project_targets.values() for group in target["target_sources"]]
    with tempfile.TemporaryDirectory(dir=build_dir) as temporary_dir:
        stage = Path(temporary_dir)
        vala_object = stage / "vala.o"
        vala_groups = [group for group in groups if group.get("language") == "vala"]
        subprocess.run(vala_command(compiler, flags, vala_groups, vala_object), check=True)

        objects = [vala_object]
        for group in groups:
            if group.get("language") in ("c", "objc"):
                for source in group["sources"]:
                    native_object = stage / f"native-{len(objects)}.o"
                    subprocess.run([*group["compiler"], *group["parameters"],
                                    "-c", source, "-o", native_object], cwd=build_dir, check=True)
                    objects.append(native_object)

        binary = stage / "parla-cli"
        subprocess.run([*linker["linker"], "-o", binary, *objects, *link_flags],
                       cwd=build_dir, check=True)
        binary.replace(cli["filename"][0])


if __name__ == "__main__":
    try:
        build_cli(Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3:])
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(f"cli-cfabric: {error}")
