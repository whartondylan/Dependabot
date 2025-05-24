# Julia support for Dependabot

This package provides Julia support for [Dependabot](https://github.com/dependabot/dependabot-core).

It handles updates for packages managed through Julia's package manager and parses `Project.toml`/`Manifest.toml` files.

## Supported Features

- Parsing of `Project.toml` and `Manifest.toml` files
- Version resolution and dependency updates
- Support for standard Julia semantic versioning
- Integration with Julia's General registry
- Cross-platform compatibility

## Julia Documentation References

For more information about Julia package management, see:

- [Julia Documentation](https://docs.julialang.org/en/v1/)
- [Pkg.jl Documentation](https://pkgdocs.julialang.org/v1/)
- [Project.toml and Manifest.toml format](https://pkgdocs.julialang.org/v1/toml-files/)
- [Julia semantic versioning](https://pkgdocs.julialang.org/v1/compatibility/)

## Current Limitations

- Custom/private registries are not currently fully supported
- Registry authentication is not implemented
- Full version history parsing from registries is limited

## Files Handled

- `Project.toml` / `JuliaProject.toml` - Main project files
- `Manifest.toml` / `JuliaManifest.toml` - Lock files
- `Manifest-vX.Y.toml` / `JuliaManifest-vX.Y.toml` - Version-specific lock files

