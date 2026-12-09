# Hardware Test Results

Record physical test results here. One file per test run, named
`YYYY-MM-DD_<hostname>.md`.

**Rules:**
- Record the full configuration: date, kernel, driver, GPU BDF, link speed
  and width at **both ends** of the link (GPU and root port).
- Mark each regression ID (R01-R18) as PASS / FAIL / PENDING.
- Never mark a test as PASS if it was not actually performed.
- Note any unexpected PCIe/AER errors.

## Template

```markdown
# Hardware Test Run — <date> — <hostname>

## Configuration
- Kernel: <uname -r>
- NVIDIA driver: <version or "not loaded">
- Distro: <PRETTY_NAME>
- CMP 30HX BDF: <e.g. 0000:01:00.0>
- Root port BDF: <e.g. 0000:00:01.0>
- GPU LnkCap: <speed x width>
- GPU LnkSta (before): <speed x width>
- Root port LnkCap: <speed x width>
- Root port LnkSta (before): <speed x width>

## Results
| ID | Scenario | Result | Notes |
|----|----------|--------|-------|
| R01 | No CMP connected | PENDING | |
| R02 | One CMP at Gen1 | PENDING | |
| ... | ... | ... | |

## Link state after
- GPU LnkSta (after): <speed x width>
- Root port LnkSta (after): <speed x width>

## PCIe/AER errors observed
<none / list>

## Conclusion
<summary>
```

## Recorded runs

(none yet — physical testing pending on target hardware)
