# Working on Perlanet

- Start with [CONTRIBUTING.md](CONTRIBUTING.md) for the architecture, local setup, and test map.
- Use `prove -l t` to test the checkout. `t/07_page.t` requires a live HTTPS feed. The guide gives an offline test command and a CLI smoke test.
- For CLI changes, follow `bin/perlanet` through `Perlanet::Simple`. Its Moose roles change what the base class does during fetching, HTML cleanup, and rendering.
- Keep user-facing options documented in the CLI's POD and public methods documented in the relevant module's POD. Update `MANIFEST` for files that belong in the CPAN distribution.
