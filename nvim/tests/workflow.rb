require "open3"
require "tmpdir"
require "yaml"

def release_request(script, version)
  Dir.mktmpdir do |dir|
    env = { "RELEASE" => version, "PATH" => "" }
    stub = 'gh() { echo "$*" >&2; exit; }'
    _, request, status = Open3.capture3(env, "/bin/bash", "-eu", "-c", "#{stub}\n#{script}",
                                       chdir: dir, unsetenv_others: true)
    request.strip if status.success?
  end
end

jobs = Dir[".github/workflows/nvim*.yml"].flat_map do |path|
  workflow = YAML.safe_load(File.read(path))
  triggers = workflow["on"] || workflow[true] # YAML 1.1 reads on as true.
  next [] unless triggers.is_a?(Hash) && triggers["schedule"]&.any?

  workflow.fetch("jobs").values
end
abort "No scheduled Neovim workflow" if jobs.empty?

covered = jobs.any? do |job|
  next if job.key?("if") && job["if"] != "github.repository == 'noir4y/dotfiles'"

  matrix = job.dig("strategy", "matrix") || {}
  excluded = matrix.fetch("exclude", []).map { |entry| entry["nvim"] }
  versions = matrix.fetch("nvim", []) - excluded
  next unless (%w[v0.12.0 stable] - versions).empty?
  next unless job.dig("strategy", "fail-fast") == false
  next if job["continue-on-error"]

  required = job.fetch("steps").reject { |step| step.key?("if") || step["continue-on-error"] }
  verify = required.index { |step| step["run"]&.strip == "nvim -l nvim/tests/verify.lua" }
  next unless verify

  required.take(verify).any? do |step|
    next unless step.dig("env", "RELEASE") == '${{ matrix.nvim }}'

    script = step.fetch("run")
    release_request(script, "v0.12.0") == "api repos/neovim/neovim/releases/tags/v0.12.0" &&
      release_request(script, "stable") == "api repos/neovim/neovim/releases/latest"
  end
end
abort "Expected independent full verification on Neovim v0.12.0 and stable" unless covered
puts "Neovim workflow tests passed"
