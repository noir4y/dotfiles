require "yaml"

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
  install = required.index do |step|
    step.dig("env", "RELEASE") == '${{ matrix.nvim }}' && step["run"]&.include?("$RELEASE")
  end
  verify = required.index { |step| step["run"]&.strip == "nvim -l nvim/tests/verify.lua" }
  install && verify && install < verify
end
abort "Expected independent full verification on Neovim v0.12.0 and stable" unless covered
puts "Neovim workflow tests passed"
