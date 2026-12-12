# Repository and development guide

[Back to project README](../README.md)

## Repository layout

| Location | Purpose |
|---|---|
| Root Terraform files | Current automated stack |
| terraform/modules/ | Reusable infrastructure modules |
| application/ | Java service and tests |
| kubernetes/ | Workload and add-on manifests |
| monitoring/ | Helm values, dashboard and alert manifests |
| scripts/ | Installation, delivery, verification and cleanup |
| Development archive | Standalone regression tests and legacy Terraform roots; CI retrieves pinned tests |
| .github/workflows/ | CI validation |
| docs/ | Operational documentation |

## Development archive

The [archive/development branch](https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks/tree/archive/development) preserves the standalone regression suite and retired Terraform roots. The release tree retains the application tests used by Maven and runtime health checks. CI retrieves the archived regression suite at a pinned commit and runs it against the current checkout; it does not apply AWS infrastructure. Do not delete or migrate legacy state as part of repository cleanup.

## Development and CI

The supported infrastructure configuration is the root Terraform module. Use the original reviewed checkout and state for an existing deployment. The archived roots are historical references and must not be used to recover or recreate a current workload.

GitHub Actions retrieves the pinned archive tests and validates the current checkout without applying AWS infrastructure. See [validation](validation.md) and [architecture](architecture.md) for the scope and root configuration responsibilities.
