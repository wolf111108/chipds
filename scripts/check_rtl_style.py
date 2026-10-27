#!/usr/bin/env python3
"""Enforce the mechanically checkable RTL-STYLE subset using slang syntax.

This gate supplements the 96-row manual review. It is not a synthesis, STA,
CDC or semantic-equivalence proof. Raw text checks apply to the two production
source directories; syntax checks use the actual production filelist/profile.
"""
from __future__ import annotations
import json
import os
from pathlib import Path
import re
from pyslang.driver import Driver

ROOT = Path(__file__).resolve().parents[1]


def is_comb(node):
    while node is not None:
        if str(node.kind) == 'SyntaxKind.AlwaysBlock':
            return 'posedge' not in str(node.statement) and 'negedge' not in str(node.statement)
        node = node.parent
    return False


def connection_only(expr):
    """Slices and fixed concatenations are wiring; runtime operations aren't."""
    if expr is None:
        return True  # Unused OUTPUTS allowed; compiler checks dangling inputs.
    kind = str(expr.kind).split('.')[-1]
    if kind in ('SimplePropertyExpr', 'SimpleSequenceExpr', 'ParenthesizedExpression'):
        return connection_only(expr.expr)
    if kind in ('IdentifierName', 'IdentifierSelectName', 'IntegerLiteralExpression',
                'IntegerVectorExpression', 'UnbasedUnsizedLiteralExpression', 'StringLiteralExpression'):
        return True
    if kind == 'ConcatenationExpression':
        return all(connection_only(e) for e in expr.expressions if hasattr(e, 'sourceRange'))
    if kind == 'MultipleConcatenationExpression':
        return connection_only(expr.concatenation)
    return False


def syntax_violations(root):
    failures = []
    def fail(node, rule, message):
        failures.append((node, rule, message))
    def visit(node):
        kind = str(getattr(node, 'kind', '')).split('.')[-1]
        if kind == 'ConditionalStatement' and is_comb(node):
            if node.elseClause and str(node.elseClause.clause.kind).endswith('.ConditionalStatement'):
                fail(node, 'COND-01', 'else-if in combinational logic')
        if kind in ('WildcardPortConnection', 'OrderedPortConnection'):
            fail(node, 'INT-01', 'use explicit named connections')
        if kind == 'NamedPortConnection':
            if not str(node.openParen).strip():
                fail(node, 'INT-01', 'implicit .port shorthand')
            if not connection_only(node.expr):
                fail(node, 'INT-02', 'port expression must be a named signal or wiring')
        if kind == 'HierarchyInstantiation':
            module = node.type.valueText
            expected = 'u_' + module.lower()
            for inst in node.instances:
                if not hasattr(inst, 'decl'): continue
                name = inst.decl.name.valueText
                if name != expected and not name.startswith(expected+'_'):
                    fail(inst, 'NAM-06', f'{name}: expected {expected}[_suffix]')
        if kind in ('AssignmentExpression', 'NonblockingAssignmentExpression'):
            if is_comb(node) and kind == 'NonblockingAssignmentExpression':
                fail(node, 'COM-01', 'nonblocking assignment in combinational process')
    root.visit(visit)
    return failures


def main():
    os.chdir(ROOT)
    failures = []
    files = sorted((ROOT/'rtl_v2').rglob('*.v')) + sorted((ROOT/'rtl/dsp').glob('*.sv'))
    files += [ROOT/'rtl_v2/config_v2.vh']
    for path in files:
        source = path.read_text()
        relative = path.relative_to(ROOT).as_posix()
        if '\t' in source: failures.append(f'{relative}: FMT-01: tab indentation')
        if not re.search(r'// =+\n// File: '+re.escape(path.name), source):
            failures.append(f'{relative}: DOC-01: bounded header missing')
        if path.suffix != '.vh' and ('`default_nettype none' not in source or '`default_nettype wire' not in source):
            failures.append(f'{relative}: TYP-01: explicit nettype guard missing')
        if len(re.findall(r'^module\s',source,re.M)) > 1:
            failures.append(f'{relative}: ORG-01: multiple modules')
        for line,text in enumerate(source.splitlines(),1):
            code=re.sub(r'"(?:\\.|[^"\\])*"', '""', text).split('//')[0]
            if code.count(';')>1 and not re.search(r'\bfor\s*\(',code):
                failures.append(f'{relative}:{line}: FMT-02: multiple statements')
    driver=Driver();driver.addStandardArgs();driver.setTerminalColorsEnabled(False)
    command='slang -f rtl_v2/filelist_v2.f --top bsc_accel_v2 -DV2_P=2 -DV2_C=16 -DV2_USE_DSP48E1=0'
    if not (driver.parseCommandLine(command) and driver.processOptions() and driver.parseAllSources()):
        driver.reportParseDiags();return 1
    for tree in driver.syntaxTrees:
        for node,rule,message in syntax_violations(tree.root):
            loc=driver.sourceManager.getFullyExpandedLoc(node.sourceRange.start)
            failures.append(f'{driver.sourceManager.getFileName(loc)}:{driver.sourceManager.getLineNumber(loc)}: {rule}: {message}')
    for failure in failures: print(failure)
    print(f'RTL_STYLE: files={len(files)} violations={len(failures)}; manual/SYN/STA rules reported separately')
    return int(bool(failures))


if __name__=='__main__':
    raise SystemExit(main())
