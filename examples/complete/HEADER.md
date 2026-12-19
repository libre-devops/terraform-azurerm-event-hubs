<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the full surface across two namespaces. The first is the Entra-only posture (the
default): auto-inflate, the default system-assigned identity, a locked-down network ruleset with
trusted services allowed, consumer groups, capture archiving into a real storage container, and a
schema group.
The second demonstrates the SAS path for clients that cannot do Entra ID: local auth flipped on
(the module validates the contradiction otherwise) with namespace and hub scoped authorization
rules, which the local_auth_is_visible check deliberately surfaces at plan time. The environment
comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
