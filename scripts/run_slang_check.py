#!/usr/bin/env python3
"""Compile/elaborate the SystemVerilog design with pyslang."""

from __future__ import annotations

import sys
from pathlib import Path


def main() -> int:
    project = Path(__file__).resolve().parents[1]
    dependency_dir = project / "work" / "python-packages"
    if dependency_dir.exists():
        sys.path.insert(0, str(dependency_dir))

    try:
        import pyslang
    except ImportError:
        print("pyslang is unavailable; install it with: python -m pip install pyslang")
        return 2

    source_manager = pyslang.SourceManager()
    preprocessor_options = pyslang.parsing.PreprocessorOptions()
    preprocessor_options.additionalIncludePaths = [str(project / "tb")]
    options = pyslang.Bag()
    options.preprocessorOptions = preprocessor_options
    source_files = [
        project / "rtl" / "unsigned_divider.sv",
        project / "rtl" / "softmax_exp_approx.sv",
        project / "rtl" / "softmax_bf16.sv",
        project / "rtl" / "softmax_axis_kv260.sv",
        project / "tb" / "tb_softmax_bf16.sv",
    ]
    syntax_trees = [
        pyslang.syntax.SyntaxTree.fromFile(str(path), source_manager, options)
        for path in source_files
    ]
    compilation = pyslang.ast.Compilation()
    for tree in syntax_trees:
        compilation.addSyntaxTree(tree)
    compilation.getRoot()
    diagnostics = list(compilation.getAllDiagnostics())
    engine = pyslang.DiagnosticEngine(compilation.sourceManager)
    errors = 0
    for diagnostic in diagnostics:
        print(engine.formatMessage(diagnostic))
        if diagnostic.isError():
            errors += 1
    if errors:
        print(f"FAIL: {errors} SystemVerilog error(s)")
        return 1
    print(f"PASS: SystemVerilog parsed and elaborated ({len(diagnostics)} diagnostic(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
