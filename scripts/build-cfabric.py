#!/usr/bin/env python3
"""Compile a Parla executable's Vala sources with CFabric."""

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


def build(target_name, build_dir, compiler, flags):
    info = build_dir / "meson-info" / "intro-targets.json"
    targets = json.loads(info.read_text(encoding="utf-8"))
    executable = next(target for target in targets if target["name"] == target_name)
    linker = next(group for group in executable["target_sources"] if "linker" in group)

    # Replace the project's archives with a single Vala object and the
    # hand-written native objects. Keep Meson's external library flags.
    archives = {Path(target["filename"][0]): target for target in targets
                if target["type"] == "static library"}
    project_targets = {executable["id"]: executable}
    link_flags = []
    for flag in linker["parameters"]:
        library = archives.get(build_dir / flag)
        if library is not None:
            project_targets[library["id"]] = library
        else:
            link_flags.append(flag)

    groups = [group for target in project_targets.values() for group in target["target_sources"]]
    # Generate Meson's custom inputs without building its valac-generated C.
    custom_outputs = {path for target in targets if target["type"] == "custom"
                      for path in target["filename"]}
    inputs = dict.fromkeys(path for group in groups if "language" in group
                          for path in group["sources"] + group["generated_sources"]
                          if path in custom_outputs)
    if inputs:
        subprocess.run(["ninja", "-C", build_dir,
                        *(Path(path).relative_to(build_dir) for path in inputs)], check=True)

    with tempfile.TemporaryDirectory(dir=build_dir) as temporary_dir:
        stage = Path(temporary_dir)
        vala_object = stage / "vala.o"
        vala_groups = [group for group in groups if group.get("language") == "vala"]
        if target_name == "parla":
            flags = [*flags, "--vala-c-header=pixbuf_animation_compat.h",
                     "--vala-c-header=qr_svg_compat.h"]
        subprocess.run(vala_command(compiler, flags, vala_groups, vala_object), check=True)

        objects = [vala_object]
        for group in groups:
            if group.get("language") not in ("c", "objc"):
                continue
            native_sources = group["sources"] + [path for path in group["generated_sources"]
                                                if path in inputs]
            for source in native_sources:
                native_object = stage / f"native-{len(objects)}.o"
                subprocess.run([*group["compiler"], *group["parameters"],
                                "-c", source, "-o", native_object], cwd=build_dir, check=True)
                objects.append(native_object)

        output = Path(executable["filename"][0])
        binary = stage / output.name
        subprocess.run([*linker["linker"], "-o", binary, *objects, *link_flags],
                       cwd=build_dir, check=True)
        if target_name == "parla":
            helpers = [target["name"] for target in targets if target["type"] == "executable"
                       and target["name"] in ("parla-webxdc", "parla-webxdc-launcher")]
            if helpers:
                subprocess.run(["meson", "compile", "-C", build_dir, *helpers], check=True)
        binary.replace(output)


if __name__ == "__main__":
    target_name, build_dir, compiler, *flags = sys.argv[1:]
    try:
        build(target_name, Path(build_dir).resolve(), compiler, flags)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(f"{target_name}: {error}")
