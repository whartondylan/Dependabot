# typed: strong
# frozen_string_literal: true

require "excon"
require "dependabot/metadata_finders"
require "dependabot/metadata_finders/base"
require "dependabot/registry_client"
require "dependabot/julia/registry_client"
require "uri" # Required for URI.parse
require "toml-rb" # Required for TOML parsing

module Dependabot
  module Julia
    class MetadataFinder < Dependabot::MetadataFinders::Base
      extend T::Sig

      # The public source_url method is inherited from Base.
      # We need to implement look_up_source as a private method.

      private

      sig { override.returns(T.nilable(Dependabot::Source)) }
      def look_up_source
        # Try using DependabotHelper.jl first for more accurate results
        url_string = source_url_from_julia_helper ||
                     source_url_from_dependency_files ||
                     source_url_from_registry ||
                     fallback_source_url

        return nil unless url_string

        parse_source_url(url_string)
      end

      sig { returns(T.nilable(String)) }
      def source_url_from_julia_helper
        result = registry_client.find_package_source_url(dependency.name)
        error = T.cast(result["error"], T.nilable(T.any(String, T::Boolean)))
        return nil if error

        T.cast(result["source_url"], T.nilable(String))
      rescue StandardError => e
        Dependabot.logger.warn("Failed to get source URL from Julia helper: #{e.message}")
        nil
      end

      sig { returns(Dependabot::Julia::RegistryClient) }
      def registry_client
        @registry_client ||= T.let(
          Dependabot::Julia::RegistryClient.new(
            credentials: credentials
          ),
          T.nilable(Dependabot::Julia::RegistryClient)
        )
      end

      sig { params(url_string: String).returns(T.nilable(Dependabot::Source)) }
      def parse_source_url(url_string)
        uri = URI.parse(url_string)
        hostname = uri.host
        return nil unless hostname

        # Extract repository path and clean it
        path = T.must(uri.path).delete_prefix("/").delete_suffix(".git")
        path_parts = path.split("/")
        return nil if path_parts.length < 2

        repo = "#{path_parts[0]}/#{path_parts[1]}"

        # Determine the provider based on hostname
        provider = case hostname
                   when "github.com" then "github"
                   when "gitlab.com" then "gitlab"
                   when /\A.*\.gitlab\.io\z/ then "gitlab"
                   else
                     Dependabot.logger.info("Unknown SCM provider for #{hostname}, using generic")
                     return nil # Return nil for unknown providers
                   end

        Dependabot::Source.new(
          provider: provider,
          repo: repo
        )
      rescue URI::InvalidURIError => e
        Dependabot.logger.error("Invalid URI for dependency #{dependency.name}: #{url_string} - #{e.message}")
        nil
      end

      sig { returns(T.nilable(String)) }
      def source_url_from_dependency_files
        # MetadataFinder doesn't have access to dependency_files
        # This would typically be handled by FileParser or other components
        # For now, we'll skip this strategy and rely on registry and fallback
        nil
      end

      sig { returns(T.nilable(String)) }
      def source_url_from_registry
        # Use RegistryClient to fetch package information from Julia registry

        Dependabot::Julia::RegistryClient.new(credentials: credentials)

        # For now, we don't have a specific method to get repo URL from RegistryClient
        # This would require extending RegistryClient to parse Package.toml files
        # which contain repository information

        # TODO: Extend RegistryClient to fetch repository URLs from Package.toml files
        # package_info = registry_client.fetch_package_info(dependency.name)
        # return package_info["repository"] if package_info

        nil
      rescue StandardError => e
        Dependabot.logger.debug("Failed to fetch from registry: #{e.message}")
        nil
      end

      sig { returns(T.nilable(String)) }
      def fallback_source_url
        # Generate GitHub URLs based on common Julia package patterns
        package_name = dependency.name

        # Common patterns for Julia packages
        possible_urls = [
          "https://github.com/JuliaLang/#{package_name}.jl",
          "https://github.com/Julia#{package_name}/#{package_name}.jl",
          "https://github.com/#{package_name}/#{package_name}.jl",
          "https://github.com/JuliaStats/#{package_name}.jl",
          "https://github.com/JuliaML/#{package_name}.jl",
          "https://github.com/JuliaOpt/#{package_name}.jl"
        ]

        # For now, we can't verify which URL exists without making HTTP requests
        # Return the most common pattern as a best guess
        possible_urls.first
      end
    end
  end
end

Dependabot::MetadataFinders.register("julia", Dependabot::Julia::MetadataFinder)
