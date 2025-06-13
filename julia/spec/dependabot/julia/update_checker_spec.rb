# typed: false
# frozen_string_literal: true

require "spec_helper"
require "dependabot/dependency"
require "dependabot/dependency_file"
require "dependabot/julia/update_checker"

RSpec.describe Dependabot::Julia::UpdateChecker do
  let(:checker) do
    described_class.new(
      dependency: dependency,
      dependency_files: dependency_files,
      credentials: credentials,
      ignored_versions: ignored_versions,
      security_advisories: security_advisories
    )
  end

  let(:dependency) do
    Dependabot::Dependency.new(
      name: "Example",
      version: "0.4.1",
      requirements: [{
        file: "Project.toml",
        requirement: "0.4",
        groups: ["dependencies"],
        source: nil
      }],
      package_manager: "julia"
    )
  end

  let(:dependency_files) do
    [project_file, manifest_file]
  end

  let(:project_file) do
    Dependabot::DependencyFile.new(
      name: "Project.toml",
      content: fixture("projects", "basic", "Project.toml")
    )
  end

  let(:manifest_file) do
    Dependabot::DependencyFile.new(
      name: "Manifest.toml",
      content: fixture("projects", "basic", "Manifest.toml")
    )
  end

  let(:credentials) { [] }
  let(:ignored_versions) { [] }
  let(:security_advisories) { [] }

  before do
    # Mock the registry client to avoid actual network calls
    allow_any_instance_of(Dependabot::Julia::RegistryClient).to receive(:fetch_latest_version)
      .with("Example").and_return(Gem::Version.new("0.5.5"))
  end

  describe "#latest_version" do
    subject(:latest_version) { checker.latest_version }

    it "returns a version" do
      expect(latest_version).to eq(Gem::Version.new("0.5.5"))
    end

    context "when no latest version is found" do
      before do
        allow_any_instance_of(Dependabot::Julia::RegistryClient).to receive(:fetch_latest_version)
          .with("Example").and_return(nil)
      end

      it "returns nil" do
        expect(latest_version).to be_nil
      end
    end
  end

  describe "#latest_resolvable_version" do
    subject(:latest_resolvable_version) { checker.latest_resolvable_version }

    it "returns the latest version" do
      expect(latest_resolvable_version).to eq(Gem::Version.new("0.5.5"))
    end
  end

  describe "#latest_resolvable_version_with_no_unlock" do
    subject(:latest_resolvable_version_with_no_unlock) { checker.latest_resolvable_version_with_no_unlock }

    context "when current requirement allows latest version" do
      before do
        # Mock a requirement that allows the new version
        allow_any_instance_of(Dependabot::Julia::Requirement).to receive(:satisfied_by?)
          .with(Gem::Version.new("0.5.5")).and_return(true)
      end

      it "returns the latest version" do
        expect(latest_resolvable_version_with_no_unlock).to eq(Gem::Version.new("0.5.5"))
      end
    end

    context "when current requirement does not allow latest version" do
      before do
        # Mock a requirement that does not allow the new version
        allow_any_instance_of(Dependabot::Julia::Requirement).to receive(:satisfied_by?)
          .with(Gem::Version.new("0.5.5")).and_return(false)
      end

      it "returns nil" do
        expect(latest_resolvable_version_with_no_unlock).to be_nil
      end
    end
  end

  describe "#updated_requirements" do
    subject(:updated_requirements) { checker.updated_requirements }

    it "returns updated requirements" do
      expect(updated_requirements).to be_an(Array)
      expect(updated_requirements.first).to include(:requirement)
      expect(updated_requirements.first[:requirement]).to eq("0.5.5")
    end
  end
end
