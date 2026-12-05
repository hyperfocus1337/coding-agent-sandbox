# tflint plugins that Dockerfile.tooling installs into ~/.tflint.d of the image, so the lint-code
# hook finds them after each container recreate (~/.tflint.d is not a volume).
# Keep each version equal to the bundled hook config in coding-agent-config:
#   dot_claude/hooks/lint-code/config/dot_tflint.hcl
# tflint finds a plugin by its exact version, so a mismatch brings back the
# "Plugin not found" notice. The terraform ruleset is bundled in the tflint binary.

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

plugin "google" {
  enabled = true
  version = "0.41.0"
  source  = "github.com/terraform-linters/tflint-ruleset-google"
}
