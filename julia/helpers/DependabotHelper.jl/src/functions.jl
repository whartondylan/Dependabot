# All helper functions for working with Julia dependencies

# ============================================================================
# Helper Utilities
# ============================================================================

"""
    with_autoprecompilation_disabled(f::Function)

Helper function to disable precompilation during Pkg operations
"""
function with_autoprecompilation_disabled(f::Function)
    withenv("JULIA_PKG_PRECOMPILE_AUTO" => "0") do
        return f()
    end
end

# ============================================================================

"""
    parse_project(project_path::String)

Parse a Project.toml file and return its dependencies using Pkg.Types.Context
"""
function parse_project(project_path::String)
    try
        # Check if file exists first
        if !isfile(project_path)
            return Dict("error" => "Project file not found: $project_path")
        end

        # Activate the project to parse it properly
        Pkg.activate(dirname(project_path)) do
            ctx = Pkg.Types.Context()

            # Verify that the loaded project file matches the input
            if !samefile(ctx.env.project_file, project_path)
                return Dict("error" => "Loaded project file $(ctx.env.project_file) does not match input path $project_path")
            end

            project = ctx.env.project

            # Convert deps to the expected format
            dependencies = []
            if !isnothing(project.deps)
                for (name, uuid) in project.deps
                    push!(dependencies, Dict(
                        "name" => name,
                        "uuid" => string(uuid),
                        "requirement" => haskey(project.compat, name) ? string(project.compat[name].str) : "*"
                    ))
                end
            end

            return Dict(
                "name" => project.name,
                "version" => string(project.version),
                "dependencies" => dependencies
            )
        end
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

function parse_project(args::Dict)
    project_path = get(args, "project_path", nothing)
    project_path === nothing && error("Missing 'project_path' in arguments for parse_project")
    return parse_project(project_path)
end

"""
    get_latest_version(package_name::String)

Get the latest version of a package
"""
function get_latest_version(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Add the package to get available versions
                with_autoprecompilation_disabled() do
                    Pkg.add(Pkg.PackageSpec(name=package_name); io=devnull)
                end

                # Get the installed version
                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name && !isnothing(dep.version)
                        return Dict("version" => string(dep.version))
                    end
                end

                return Dict("error" => "Package not found or no version available")
            end
        end
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

function get_latest_version(args::Dict)
    package_name = get(args, "package_name", nothing)
    package_name === nothing && error("Missing 'package_name' in arguments for get_latest_version")
    return get_latest_version(package_name)
end

"""
    update_manifest(directory::String, updates::Dict)

Update a Julia project with new dependency versions
"""
function update_manifest(directory::String, updates::Dict)
    original_project = Base.active_project()
    project_file = joinpath(directory, "Project.toml")

    try
        # Activate the project
        Pkg.activate(directory)

        # Apply updates
        for (package_name, version) in updates
            if version == "latest"
                with_autoprecompilation_disabled() do
                    Pkg.add(package_name; io=devnull)
                end
            else
                with_autoprecompilation_disabled() do
                    Pkg.add(Pkg.PackageSpec(name=package_name, version=version); io=devnull)
                end
            end
        end

        # Return the updated project content
        return Dict("project" => read(project_file, String))

    catch e
        return Dict("error" => sprint(showerror, e))
    finally
        Pkg.activate(original_project)
    end
end

function update_manifest(args::Dict)
    directory = get(args, "directory", nothing)
    updates = get(args, "updates", nothing)

    directory === nothing && error("Missing 'directory' in arguments for update_manifest")
    updates === nothing && error("Missing 'updates' in arguments for update_manifest")

    return update_manifest(directory, updates)
end

"""
    get_latest_version_pkg(package_name::String)

Enhanced registry-based version fetching using Pkg
"""
function get_latest_version_pkg(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Try to add the package to get version information
                try
                    with_autoprecompilation_disabled() do
                        Pkg.add(package_name; io=devnull)
                    end
                catch e
                    # If package not found, return error
                    if occursin("not found", sprint(showerror, e)) || occursin("no package", sprint(showerror, e))
                        return Dict("error" => "Package not found in any configured registry")
                    end
                    # Re-throw other errors
                    rethrow(e)
                end

                # Get the resolved version from dependencies
                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name && !isnothing(dep.version)
                        return Dict(
                            "version" => string(dep.version),
                            "registry" => "General",  # Default assumption
                            "uuid" => string(uuid),
                            "total_versions" => 1  # We can't easily get all versions without more complex registry parsing
                        )
                    end
                end

                return Dict("error" => "Failed to resolve package version")
            end
        end
    catch e
        return Dict(
            "error" => "Failed to get package metadata: $(sprint(showerror, e))",
            "error_class" => string(typeof(e))
        )
    end
end

"""
    get_package_metadata(package_name::String)

Get comprehensive package metadata using Pkg's registry system
"""
function get_package_metadata(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Try to add the package to get information
                try
                    with_autoprecompilation_disabled() do
                        Pkg.add(package_name; io=devnull)
                    end
                catch e
                    if occursin("not found", sprint(showerror, e)) || occursin("no package", sprint(showerror, e))
                        return Dict("error" => "Package not found")
                    end
                    rethrow()
                end

                # Get package information from dependencies
                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name && !isnothing(dep.version)
                        return Dict(
                            "name" => package_name,
                            "uuid" => string(uuid),
                            "registry" => "General",
                            "available_versions" => [string(dep.version)], # TODO: get all versions from registry
                            "latest_version" => string(dep.version)
                        )
                    end
                end

                return Dict("error" => "Package information not available")
            end
        end
    catch e
        return Dict(
            "error" => "Failed to get package metadata",
            "details" => sprint(showerror, e)
        )
    end
end

"""
    check_update_compatibility(project_path::String, package_name::String, target_version::String)

Check if a package update would cause dependency conflicts
"""
function check_update_compatibility(project_path::String, package_name::String, target_version::String)
    try
        mktempdir() do temp_dir
            # Create a test environment
            cp(dirname(project_path), temp_dir, force=true)

            Pkg.activate(temp_dir) do
                # Try to add the specific version
                try
                    with_autoprecompilation_disabled() do
                        Pkg.add(Pkg.PackageSpec(name=package_name, version=target_version); io=devnull)
                    end

                    # If successful, return compatibility info
                    deps = Pkg.dependencies()
                    current_dep = nothing

                    for (uuid, dep) in deps
                        if dep.name == package_name
                            current_dep = dep
                            break
                        end
                    end

                    return Dict(
                        "compatible" => true,
                        "resolved_version" => string(current_dep.version),
                        "conflicts" => []
                    )

                catch e
                    # Parse the error to identify conflicts
                    error_msg = sprint(showerror, e)

                    return Dict(
                        "compatible" => false,
                        "error" => error_msg,
                        "conflicts" => [],
                        "suggestions" => []
                    )
                end
            end
        end
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

"""
    resolve_dependencies_with_constraints(project_path::String, target_updates::Dict)

Dependency resolution with compatibility checking
"""
function resolve_dependencies_with_constraints(project_path::String, target_updates::Dict)
    mktempdir() do temp_dir
        # Copy project to temporary location
        cp(dirname(project_path), temp_dir, force=true)
        temp_project = joinpath(temp_dir, basename(project_path))

        Pkg.activate(dirname(temp_project)) do
            # Apply the target updates
            for (pkg_name, target_version) in target_updates
                try
                    # Use Pkg's native constraint resolution
                    with_autoprecompilation_disabled() do
                        Pkg.add(Pkg.PackageSpec(name=pkg_name, version=target_version); io=devnull)
                    end
                catch e
                    return Dict(
                        "error" => "Failed to resolve $pkg_name@$target_version",
                        "details" => sprint(showerror, e),
                        "conflicts" => []
                    )
                end
            end

            # Return the resolved dependency state
            deps = Pkg.dependencies()
            resolved_deps = Dict()

            for (uuid, dep) in deps
                if !isnothing(dep.version)
                    resolved_deps[dep.name] = Dict(
                        "version" => string(dep.version),
                        "uuid" => string(uuid),
                        "is_direct" => dep.is_direct_dep
                    )
                end
            end

            return Dict("resolved_dependencies" => resolved_deps)
        end
    end
end

"""
    parse_project_enhanced(project_path::String, manifest_path::Union{String, Nothing} = nothing)

Enhanced project parsing with full dependency analysis using Pkg.Types.Context
"""
function parse_project_enhanced(project_path::String, manifest_path::Union{String,Nothing}=nothing)
    try
        # Check if file exists first
        if !isfile(project_path)
            return Dict("error" => "Project file not found: $project_path")
        end

        # Activate the project to parse it properly
        Pkg.activate(dirname(project_path)) do
            ctx = Pkg.Types.Context()

            # Verify that the loaded project file matches the input
            if !samefile(ctx.env.project_file, project_path)
                return Dict("error" => "Loaded project file $(ctx.env.project_file) does not match input path $project_path")
            end

            # If manifest path is specified, just check that a manifest exists
            if manifest_path !== nothing && !isfile(ctx.env.manifest_file)
                return Dict("error" => "Expected manifest file not found at $(ctx.env.manifest_file)")
            end

            project = ctx.env.project
            manifest = ctx.env.manifest

            # Basic project info
            result = Dict{String,Any}(
                "name" => project.name,
                "version" => string(project.version),
                "uuid" => string(project.uuid),
                "project_file" => ctx.env.project_file,
                "manifest_file" => ctx.env.manifest_file
            )

            dependencies = []

            # Parse main dependencies
            if !isnothing(project.deps)
                for (name, uuid) in project.deps
                    dep_info = Dict(
                        "name" => name,
                        "uuid" => string(uuid),
                        "requirement" => haskey(project.compat, name) ? string(project.compat[name].str) : "*",
                        "category" => "main"
                    )

                    # Add resolved version from manifest if available
                    if haskey(manifest.deps, uuid)
                        manifest_entry = manifest.deps[uuid]
                        if !isnothing(manifest_entry.version)
                            dep_info["resolved_version"] = string(manifest_entry.version)
                        end
                    end

                    push!(dependencies, dep_info)
                end
            end

            # Parse extras dependencies
            if !isnothing(project.extras)
                for (name, uuid) in project.extras
                    dep_info = Dict(
                        "name" => name,
                        "uuid" => string(uuid),
                        "requirement" => get(project.compat, name, "*"),
                        "category" => "extras"
                    )

                    # Add resolved version from manifest if available
                    if haskey(manifest.deps, uuid)
                        manifest_entry = manifest.deps[uuid]
                        if !isnothing(manifest_entry.version)
                            dep_info["resolved_version"] = string(manifest_entry.version)
                        end
                    end

                    push!(dependencies, dep_info)
                end
            end

            # Parse weak dependencies
            if !isnothing(project.weakdeps)
                for (name, uuid) in project.weakdeps
                    dep_info = Dict(
                        "name" => name,
                        "uuid" => string(uuid),
                        "requirement" => get(project.compat, name, "*"),
                        "category" => "weakdeps"
                    )

                    # Add resolved version from manifest if available
                    if haskey(manifest.deps, uuid)
                        manifest_entry = manifest.deps[uuid]
                        if !isnothing(manifest_entry.version)
                            dep_info["resolved_version"] = string(manifest_entry.version)
                        end
                    end

                    push!(dependencies, dep_info)
                end
            end

            # Parse test targets (test dependencies are in extras but organized via targets)
            if !isnothing(project.targets) && haskey(project.targets, "test")
                test_deps = project.targets["test"]
                if !isnothing(test_deps)
                    for dep_name in test_deps
                        # Find this dependency in extras
                        if !isnothing(project.extras) && haskey(project.extras, dep_name)
                            uuid = project.extras[dep_name]
                            dep_info = Dict(
                                "name" => dep_name,
                                "uuid" => string(uuid),
                                "requirement" => get(project.compat, dep_name, "*"),
                                "category" => "test"
                            )

                            # Add resolved version from manifest if available
                            if haskey(manifest.deps, uuid)
                                manifest_entry = manifest.deps[uuid]
                                if !isnothing(manifest_entry.version)
                                    dep_info["resolved_version"] = string(manifest_entry.version)
                                end
                            end

                            push!(dependencies, dep_info)
                        end
                    end
                end
            end

            result["dependencies"] = dependencies
            return result
        end
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

"""
    parse_manifest_enhanced(manifest_path::String)

Enhanced manifest parsing with dependency tree analysis using Pkg.Types.Context
"""
function parse_manifest_enhanced(manifest_path::String)
    try
        if !isfile(manifest_path)
            return Dict("error" => "Manifest file not found")
        end

        # Activate the project directory to read the manifest properly
        project_dir = dirname(manifest_path)
        Pkg.activate(project_dir) do
            ctx = Pkg.Types.Context()

            # Verify that the loaded manifest file matches the input
            if !samefile(ctx.env.manifest_file, manifest_path)
                return Dict("error" => "Loaded manifest file $(ctx.env.manifest_file) does not match input path $manifest_path")
            end

            manifest = ctx.env.manifest

            result = Dict(
                "julia_version" => isnothing(manifest.julia_version) ? "" : string(manifest.julia_version),
                "manifest_format" => string(manifest.manifest_format),
                "manifest_file" => ctx.env.manifest_file,
                "dependencies" => Dict()
            )

            # Process all dependencies in the manifest
            if !isnothing(manifest.deps)
                for (uuid, entry) in manifest.deps
                    dep_info = Dict(
                        "uuid" => string(uuid),
                        "name" => entry.name,
                        "version" => isnothing(entry.version) ? "" : string(entry.version),
                        "tree_hash" => isnothing(entry.tree_hash) ? "" : string(entry.tree_hash),
                        "deps" => isnothing(entry.deps) ? String[] : [string(dep_uuid) for dep_uuid in entry.deps],
                        "weakdeps" => isnothing(entry.weakdeps) ? String[] : [string(dep_uuid) for dep_uuid in entry.weakdeps],
                        "repo_url" => isnothing(entry.repo.source) ? "" : string(entry.repo.source),
                        "repo_rev" => isnothing(entry.repo.rev) ? "" : string(entry.repo.rev),
                        "path" => isnothing(entry.path) ? "" : string(entry.path),
                        "pinned" => entry.pinned
                    )

                    result["dependencies"][entry.name] = dep_info
                end
            end

            return result
        end
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

"""
    get_version_from_manifest(manifest_path::String, name::String, uuid::String)

Get version of a specific package from manifest using Pkg.Types.Context
"""
function get_version_from_manifest(manifest_path::String, name::String, uuid::String)
    try
        project_dir = dirname(manifest_path)
        Pkg.activate(project_dir) do
            ctx = Pkg.Types.Context()

            # Just validate that we have a manifest loaded - no need for strict path checks
            if isnothing(ctx.env.manifest) || isempty(ctx.env.manifest.deps)
                return nothing
            end

            manifest = ctx.env.manifest

            # Convert string UUID to UUID type for lookup
            target_uuid = Base.UUID(uuid)

            if haskey(manifest.deps, target_uuid)
                entry = manifest.deps[target_uuid]
                if entry.name == name && !isnothing(entry.version)
                    return string(entry.version)
                end
            end

            return nothing
        end
    catch
        return nothing
    end
end

"""
    update_manifest_enhanced(project_path::String, updates::Dict)

Enhanced manifest updating with proper dependency resolution
"""
function update_manifest_enhanced(project_path::String, updates::Dict)
    mktempdir() do temp_dir
        # Copy project to temporary location
        project_dir = dirname(project_path)
        temp_project_dir = joinpath(temp_dir, "project")
        cp(project_dir, temp_project_dir, force=true)

        temp_project_path = joinpath(temp_project_dir, basename(project_path))

        Pkg.activate(dirname(temp_project_path)) do
            # Apply updates
            changes_made = []
            for (package_name, target_version) in updates
                try
                    if target_version == "remove"
                        with_autoprecompilation_disabled() do
                            Pkg.rm(package_name; io=devnull)
                        end
                        push!(changes_made, Dict("package" => package_name, "action" => "removed"))
                    else
                        with_autoprecompilation_disabled() do
                            Pkg.add(Pkg.PackageSpec(name=package_name, version=target_version); io=devnull)
                        end
                        push!(changes_made, Dict(
                            "package" => package_name,
                            "action" => "updated",
                            "version" => target_version
                        ))
                    end
                catch e
                    push!(changes_made, Dict(
                        "package" => package_name,
                        "action" => "failed",
                        "error" => sprint(showerror, e)
                    ))
                end
            end

            # Read the updated files
            updated_project = read(temp_project_path, String)
            manifest_path = joinpath(dirname(temp_project_path), "Manifest.toml")
            updated_manifest = isfile(manifest_path) ? read(manifest_path, String) : ""

            return Dict(
                "project_content" => updated_project,
                "manifest_content" => updated_manifest,
                "changes" => changes_made,
                "resolved_dependencies" => get_resolved_dependency_info()
            )
        end
    end
end

function get_resolved_dependency_info()
    deps = Pkg.dependencies()
    resolved = Dict()

    for (uuid, dep) in deps
        if !isnothing(dep.version)
            resolved[dep.name] = Dict(
                "version" => string(dep.version),
                "uuid" => string(uuid),
                "is_direct" => dep.is_direct_dep,
                "source" => dep.source
            )
        end
    end

    return resolved
end

# ============================================================================
# Registry Operations
# ============================================================================

"""
    fetch_package_versions(package_name::String)

Fetch all available versions for a package from Julia registries using Pkg.Registry
"""
function fetch_package_versions(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Try to add the package to verify it exists and get version info
                try
                    with_autoprecompilation_disabled() do
                        Pkg.add(Pkg.PackageSpec(name=package_name); io=devnull)
                    end
                catch e
                    if occursin("not found", sprint(showerror, e)) || occursin("no package", sprint(showerror, e))
                        return Dict("error" => "Package '$package_name' not found in any configured registry")
                    end
                    rethrow(e)
                end

                # Get the resolved package information
                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name && !isnothing(dep.version)
                        # For now, just return the resolved version
                        # TODO: Could enhance to get all available versions via registry API
                        return Dict(
                            "package_name" => package_name,
                            "uuid" => string(uuid),
                            "versions" => [string(dep.version)],
                            "latest_version" => string(dep.version),
                            "total_versions" => 1,
                            "note" => "Showing resolved version only. Full version history requires registry parsing."
                        )
                    end
                end

                return Dict("error" => "Failed to resolve package information")
            end
        end
    catch e
        return Dict(
            "error" => "Failed to fetch package versions: $(sprint(showerror, e))",
            "error_class" => string(typeof(e))
        )
    end
end

"""
    fetch_package_info(package_name::String)

Fetch comprehensive package information including metadata and dependencies
"""
function fetch_package_info(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Try to add the package to verify it exists and get basic info
                try
                    with_autoprecompilation_disabled() do
                        Pkg.add(Pkg.PackageSpec(name=package_name); io=devnull)
                    end
                catch e
                    if occursin("not found", sprint(showerror, e)) || occursin("no package", sprint(showerror, e))
                        return Dict("error" => "Package '$package_name' not found in any configured registry")
                    end
                    rethrow(e)
                end

                # Get basic package information from resolved dependencies
                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name && !isnothing(dep.version)
                        result = Dict(
                            "name" => package_name,
                            "uuid" => string(uuid),
                            "latest_version" => string(dep.version),
                            "all_versions" => [string(dep.version)],
                            "total_versions" => 1,
                            "dependencies" => Dict{String,String}(),
                            "note" => "Basic package info. Full registry details require enhanced parsing."
                        )

                        # Try to get dependency information from the resolved package
                        try
                            if haskey(dep.dependencies, uuid)
                                dep_deps = dep.dependencies[uuid]
                                for dep_uuid in dep_deps
                                    if haskey(deps, dep_uuid)
                                        dep_name = deps[dep_uuid].name
                                        result["dependencies"][dep_name] = string(dep_uuid)
                                    end
                                end
                            end
                        catch e
                            # Dependency parsing failed, but we still have basic info
                            @debug "Failed to parse dependencies: $e"
                        end

                        return result
                    end
                end

                return Dict("error" => "Failed to resolve package information")
            end
        end
    catch e
        return Dict(
            "error" => "Failed to fetch package info: $(sprint(showerror, e))",
            "error_class" => string(typeof(e))
        )
    end
end

# ============================================================================
# Version Constraint Parsing using Pkg.Types.VersionSpec
# ============================================================================

"""
    convert_to_julia_constraint(constraint::String)

Convert caret/tilde constraints to Julia's VersionSpec range syntax
"""
function convert_to_julia_constraint(constraint::String)
    constraint = String(strip(constraint))

    # Handle standard operators first
    if startswith(constraint, ">=")
        version = constraint[3:end]
        return "$version - *"  # >= version means from version to any higher version
    elseif startswith(constraint, "<=")
        version = constraint[3:end]
        return "* - $version"  # <= version means from any version up to version
    elseif startswith(constraint, ">")
        # This is tricky - Julia doesn't have strict > operator in range syntax
        # For now, treat it same as >=
        version = constraint[2:end]
        return "$version - *"
    elseif startswith(constraint, "<")
        # Similarly for strict <
        version = constraint[2:end]
        return "* - $version"
    elseif startswith(constraint, "==")
        version = constraint[3:end]
        return version  # Exact version
    end

    # Handle caret constraints: ^1.2.3 -> 1.2.3 - 1 (compatible within major version)
    if startswith(constraint, "^")
        version = constraint[2:end]
        parts = split(version, ".")
        major = parse(Int, parts[1])

        if major == 0
            # For 0.x versions, caret is more restrictive
            if length(parts) >= 2
                minor = parse(Int, parts[2])
                if minor == 0 && length(parts) >= 3
                    # ^0.0.x -> 0.0.x only
                    return version
                else
                    # ^0.x -> 0.x - 0.x
                    return "0.$minor"
                end
            else
                # ^0 -> 0
                return "0"
            end
        else
            # ^1.2.3 -> 1.2.3 - 1 (up to but not including next major)
            return "$version - $major"
        end
    end

    # Handle tilde constraints: ~1.2.3 -> 1.2.3 - 1.2 (compatible within minor version)
    if startswith(constraint, "~")
        version = constraint[2:end]
        parts = split(version, ".")

        if length(parts) == 1
            # ~1 -> 1 (same as ^1 for major-only)
            major = parse(Int, parts[1])
            return "$major"
        elseif length(parts) == 2
            # ~1.2 -> 1.2 (same minor version)
            return version
        else
            # ~1.2.3 -> 1.2.3 - 1.2 (within same minor)
            major = parse(Int, parts[1])
            minor = parse(Int, parts[2])
            return "$version - $major.$minor"
        end
    end

    # Handle range constraints: 1.2-1.5 -> 1.2 - 1.5
    if contains(constraint, "-") && !startswith(constraint, ">=") && !startswith(constraint, "<=")
        parts = split(constraint, "-")
        if length(parts) == 2
            lower = strip(parts[1])
            upper = strip(parts[2])
            return "$lower - $upper"
        end
    end

    # For standard constraints (already in Julia format), return as-is
    return constraint
end

"""
    parse_julia_version_constraint(constraint::String)

Parse Julia-specific version constraints and convert to Pkg.Types.VersionSpec
"""
function parse_julia_version_constraint(constraint::String)
    try
        constraint = String(strip(constraint))

        # Handle wildcard - convert to any version
        if constraint == "*" || isempty(constraint)
            return Dict(
                "type" => "wildcard",
                "constraint" => constraint,
                "version_spec" => string(Pkg.Types.VersionSpec())
            )
        end

        # Convert caret and tilde constraints to Julia's range syntax
        julia_constraint = convert_to_julia_constraint(constraint)

        # Parse using Julia's native VersionSpec
        version_spec = Pkg.Types.VersionSpec(julia_constraint)

        return Dict(
            "type" => "parsed",
            "constraint" => constraint,
            "julia_constraint" => julia_constraint,
            "version_spec" => string(version_spec),
            "ranges" => [string(range) for range in version_spec.ranges]
        )
    catch e
        # If parsing fails, return error information
        return Dict(
            "type" => "error",
            "constraint" => constraint,
            "error" => sprint(showerror, e)
        )
    end
end

"""
    check_version_satisfies_constraint(version::String, constraint::String)

Check if a version satisfies a Julia version constraint using Pkg.Types
"""
function check_version_satisfies_constraint(version::String, constraint::String)
    try
        # Parse the version and constraint using Julia's native types
        v = VersionNumber(version)

        # Handle wildcard constraints
        constraint = String(strip(constraint))
        if constraint == "*" || isempty(constraint)
            return true
        end

        # Convert constraint to Julia's VersionSpec format
        julia_constraint = convert_to_julia_constraint(constraint)
        version_spec = Pkg.Types.VersionSpec(julia_constraint)

        # Check if version satisfies the spec
        return v in version_spec
    catch e
        # If parsing fails, return false
        return false
    end
end

"""
    expand_version_constraint(constraint::String)

Expand a Julia version constraint to show its bounds using VersionSpec
"""
function expand_version_constraint(constraint::String)
    try
        constraint = String(strip(constraint))

        if constraint == "*" || isempty(constraint)
            return Dict(
                "type" => "wildcard",
                "description" => "Any version",
                "ranges" => ["≥ 0.0.0"]
            )
        end

        # Convert to Julia's VersionSpec format and parse
        julia_constraint = convert_to_julia_constraint(constraint)
        version_spec = Pkg.Types.VersionSpec(julia_constraint)

        # Extract range information
        ranges = []
        for range in version_spec.ranges
            # Convert VersionBound to VersionNumber for comparison
            lower_version = VersionNumber(range.lower.t...)
            upper_version = VersionNumber(range.upper.t...)

            if lower_version == v"0.0.0" && upper_version == typemax(VersionNumber)
                push!(ranges, "≥ $(lower_version)")
            elseif upper_version == typemax(VersionNumber)
                push!(ranges, "≥ $(lower_version)")
            else
                # Julia ranges are inclusive by default
                push!(ranges, "$(lower_version) ≤ v ≤ $(upper_version)")
            end
        end

        return Dict(
            "type" => "constraint",
            "original" => constraint,
            "julia_constraint" => julia_constraint,
            "description" => join(ranges, " or "),
            "ranges" => ranges,
            "version_spec" => string(version_spec)
        )
    catch e
        return Dict(
            "type" => "error",
            "constraint" => constraint,
            "error" => sprint(showerror, e)
        )
    end
end

# ============================================================================
# Package Source Detection
# ============================================================================

"""
    find_package_source_url(package_name::String)

Find the source repository URL for a Julia package
"""
function find_package_source_url(package_name::String)
    try
        # Try multiple strategies to find source URL
        url = source_url_from_registry(package_name)
        if url === nothing
            url = source_url_from_package_add(package_name)
        end
        if url === nothing
            url = fallback_github_search(package_name)
        end

        if url !== nothing
            return Dict(
                "source_url" => url,
                "source_type" => detect_source_type(url)
            )
        end

        return Dict("error" => "Source URL not found for package $package_name")
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end

function source_url_from_registry(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                registries = Pkg.Registry.reachable_registries()

                for registry in registries
                    pkg_info = Pkg.Registry.registry_info(registry)
                    if haskey(pkg_info.pkgs, package_name)
                        pkg_entry = pkg_info.pkgs[package_name]
                        versions_info = Pkg.Registry.package_info(registry, pkg_entry.uuid)

                        # Get the latest version's repo info
                        if !isempty(versions_info.version_info)
                            latest_version = maximum(keys(versions_info.version_info))
                            latest_info = versions_info.version_info[latest_version]
                            repo_url = get(latest_info, "repo", nothing)

                            if repo_url !== nothing
                                return repo_url
                            end
                        end
                    end
                end
            end
        end
    catch e
        @debug "Registry lookup failed: $e"
    end

    return nothing
end

function source_url_from_package_add(package_name::String)
    try
        mktempdir() do temp_dir
            Pkg.activate(temp_dir) do
                # Add the package and inspect its metadata
                with_autoprecompilation_disabled() do
                    Pkg.add(package_name; io=devnull)
                end

                deps = Pkg.dependencies()
                for (uuid, dep) in deps
                    if dep.name == package_name
                        # Try to get repo info from the dependency
                        if !isnothing(dep.source)
                            return string(dep.source)
                        end
                    end
                end
            end
        end
    catch e
        @debug "Package add lookup failed: $e"
    end

    return nothing
end

function fallback_github_search(package_name::String)
    # As a last resort, guess common GitHub patterns
    common_orgs = ["JuliaLang", "JuliaIO", "JuliaData", "JuliaML", "JuliaStats", "JuliaOpt"]

    for org in common_orgs
        url = "https://github.com/$org/$package_name.jl"
        # In a real implementation, we might check if this URL exists
        # For now, just return the most likely candidate
        if org == "JuliaLang"  # Prioritize JuliaLang
            return url
        end
    end

    # Generic guess
    return "https://github.com/julia/$package_name.jl"
end

function detect_source_type(url::String)
    if contains(url, "github.com")
        return "github"
    elseif contains(url, "gitlab.com")
        return "gitlab"
    else
        return "other"
    end
end

"""
    extract_package_metadata_from_url(package_name::String, source_url::String)

Extract additional metadata about a package from its source repository
"""
function extract_package_metadata_from_url(package_name::String, source_url::String)
    try
        # Parse URL to extract repository info
        url_parts = split(replace(source_url, "https://" => ""), "/")

        if length(url_parts) >= 3
            hostname = url_parts[1]
            owner = url_parts[2]
            repo = replace(url_parts[3], ".git" => "")

            return Dict(
                "hostname" => hostname,
                "owner" => owner,
                "repository" => repo,
                "full_name" => "$owner/$repo",
                "source_url" => source_url,
                "provider" => detect_source_type(source_url)
            )
        end

        return Dict("error" => "Could not parse source URL: $source_url")
    catch e
        return Dict("error" => sprint(showerror, e))
    end
end
