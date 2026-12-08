#!/usr/bin/env python3
"""Run the assertion-only XCTest cases when only Command Line Tools are installed.

The checked-in tests remain ordinary XCTest tests. This runner supplies only the
two assertion functions they use; it does not mock any production behavior.
"""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
build_context = tempfile.TemporaryDirectory(prefix='exeunt-tests-')
build = Path(build_context.name)
parts = ['''import Foundation
class XCTestCase {}
var assertionCount = 0
var failureCount = 0
func XCTAssertTrue(_ expression: @autoclosure () -> Bool, file: StaticString = #fileID, line: UInt = #line) {
    assertionCount += 1
    if !expression() { failureCount += 1; print("FAIL expected true at \\(file):\\(line)") }
}
func XCTAssertFalse(_ expression: @autoclosure () -> Bool, file: StaticString = #fileID, line: UInt = #line) {
    XCTAssertTrue(!expression(), file: file, line: line)
}
''']
calls = []
for source in sorted((root / 'ExeuntTests').glob('*Tests.swift')):
    text = source.read_text()
    name = re.search(r'final class (\w+): XCTestCase', text).group(1)
    text = text.replace('import XCTest', '').replace('@testable import Exeunt', '')
    parts.append(text)
    for method in re.findall(r'func (test\w+)\(\)', text):
        calls.append(f'{name}().{method}()')
parts.extend(calls)
parts.append(f'print("Executed {len(calls)} test cases, \\(assertionCount) assertions, \\(failureCount) failures")')
parts.append('exit(failureCount == 0 ? 0 : 1)')
main = build / 'main.swift'
main.write_text('\n'.join(parts))
binary = build / 'regression-tests'
subprocess.run(['/usr/bin/swiftc', '-module-cache-path', str(build / 'module-cache'),
                str(root / 'Exeunt/QuitPolicy.swift'), str(root / 'Exeunt/CloseEvidence.swift'),
                str(main), '-o', str(binary)], check=True)
subprocess.run([str(binary)], check=True)
build_context.cleanup()
