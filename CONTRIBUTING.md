# Contributing

Thanks for your interest in contributing to the CMP 30HX PCIe Gen2 unlock!

## Ground rules

1. **Do not modify the main branch directly.** Create a feature branch.
2. **Inspect before modifying.** Read the code and docs for the component you
   are changing.
3. **One task at a time.** Test after each change.
4. **No invented compatibility.** Never claim support for hardware or driver
   versions that have not been tested. Mark untested as untested.
5. **No privileged installs in automated tests.** CI tests must not require
   root or modify the system.
6. **No real PHY writes in CI.** Hardware tests run outside CI and are
   documented individually.
7. **Every register modification needs a recovery path.** Snapshots, rollback,
   and verification are mandatory.
8. **No claiming physical success from a compile.** Building the module is not
   proof that the unlock works.

## Development setup

```bash
# Build the kernel module (needs kernel headers for your kernel)
make

# Run unit tests (no hardware needed)
make test

# Run installer tests (no system modification)
./tests/installer/run_tests.sh

# Lint
shellcheck *.sh
shfmt -d *.sh
```

## Code style

- **Kernel module**: follow the Linux kernel coding style. Run
  `scripts/checkpatch.pl` on changes.
- **Shell scripts**: pass `shellcheck` and `shfmt`.
- **C header** (`include/phy_gen2_registers.h`): keep it pure (no kernel
  dependencies beyond basic types) so it stays unit-testable.

## Commit messages

Use clear, imperative-mood messages:

```
fix(module): release root port reference after retrain loop
feat(installer): add --no-deps flag
docs: document PL_LINK_RATE read-back behavior
```

## Testing your changes

- Add unit tests for any new pure logic in `include/phy_gen2_registers.h`.
- Add installer tests for any new installer behavior.
- If you change the module, run the physical regression suite (R01-R18) on
  real hardware and record the results in `tests/hardware/results/`.

## Reporting issues

- Use GitHub issues for bugs and feature requests.
- For **security vulnerabilities**, report privately (see `SECURITY.md`),
  not in a public issue.

## License

By contributing, you agree that your contributions will be licensed under the
MIT License (see `LICENSE`).
