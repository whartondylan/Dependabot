module DependabotHelper

import JSON
import Pkg
using PrecompileTools

include("functions.jl")

# Main entry point that processes the input JSON and calls the appropriate function
function run()
    input = readline()
    result = run(input)
    println(result)

    # Exit with error code if there was an error
    parsed_result = JSON.parse(result)
    if haskey(parsed_result, "error")
        exit(1)
    end
end

function run(input::String)
    result = try
        input = JSON.parse(input)
        func_name = input["function"]
        args = input["args"]

        function_result = if func_name == "parse_project"
            parse_project_enhanced(args["project_path"], get(args, "manifest_path", nothing))
        elseif func_name == "parse_manifest"
            parse_manifest_enhanced(args["manifest_path"])
        elseif func_name == "update_manifest"
            update_manifest_enhanced(args["project_path"], args["updates"])
        elseif func_name == "get_latest_version"
            get_latest_version(args)
        elseif func_name == "get_latest_version_pkg"
            get_latest_version_pkg(args["package_name"])
        elseif func_name == "fetch_package_versions"
            fetch_package_versions(args["package_name"])
        elseif func_name == "parse_julia_version_constraint"
            parse_julia_version_constraint(args["constraint"])
        elseif func_name == "check_version_satisfies_constraint"
            check_version_satisfies_constraint(args["version"], args["constraint"])
        elseif func_name == "expand_version_constraint"
            expand_version_constraint(args["constraint"])
        elseif func_name == "get_package_metadata"
            get_package_metadata(args["package_name"])
        elseif func_name == "check_update_compatibility"
            check_update_compatibility(args["project_path"], args["package_name"], args["target_version"])
        elseif func_name == "resolve_dependencies_with_constraints"
            resolve_dependencies_with_constraints(args["project_path"], args["target_updates"])
        elseif func_name == "parse_project_enhanced"
            parse_project_enhanced(args["project_path"], get(args, "manifest_path", nothing))
        elseif func_name == "parse_manifest_enhanced"
            parse_manifest_enhanced(args["manifest_path"])
        elseif func_name == "update_manifest_enhanced"
            update_manifest_enhanced(args["project_path"], args["updates"])
        elseif func_name == "fetch_package_info"
            fetch_package_info(args["package_name"])
        elseif func_name == "find_package_source_url"
            find_package_source_url(args["package_name"])
        elseif func_name == "extract_package_metadata_from_url"
            extract_package_metadata_from_url(args["package_name"], args["source_url"])
        else
            Dict("error" => "Unknown function: $func_name")
        end

        # Check if the function result itself contains an error
        if isa(function_result, Dict) && haskey(function_result, "error")
            function_result
        else
            Dict("result" => function_result)
        end
    catch err
        Dict(
            "error" => string(err),
            "error_class" => string(typeof(err))
        )
    end
    return JSON.json(result)
end

include("precompile.jl")

end # module
