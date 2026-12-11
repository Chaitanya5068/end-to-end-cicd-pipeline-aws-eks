# AWS console and private administration

After successful deployment, use `terraform output` for individual access URLs, `terraform output -raw platform_summary` for the formatted platform access directory, and `terraform output -json aws_console_urls` for the existing AWS console link map. Sign in to the correct AWS account and region.

The application URL and its health, version and info API links are public through the application ALB. The EKS, ECR, S3, CloudWatch, billing, Backup and SNS links are authenticated AWS console entry points. Backup and SNS outputs are omitted when the corresponding features are disabled. Cost Explorer is account-wide. The CloudWatch console link opens the general service; `terraform output -raw cloudwatch_dashboard_url` opens the Terraform-managed overview dashboard after apply. See [CloudWatch dashboard](cloudwatch-dashboard.md).

## Private dashboard destinations

| Service | Local URL after port forwarding |
| --- | --- |
| Jenkins | http://localhost:8080 |
| SonarQube | http://localhost:9000 |
| Grafana application dashboard | http://localhost:3000/d/devops-java-app-overview |
| Prometheus | http://localhost:9090 |
| Alertmanager | http://localhost:9093 |

These URLs are reserved local destinations, not live public endpoints. Use the tunnel launcher described below. Local port availability, authenticated tunnels, Kubernetes port forwarding through the bootstrap instance and service login are prerequisites to actual browser access. The outputs do not start tunnels, check current readiness, expose services or contain credentials.

Use Systems Manager Session Manager in the AWS console to open a browser shell on the authorized Jenkins or private bootstrap instance. No local AWS CLI, Session Manager plugin or Kubernetes tools are required for this shell workflow. The private bootstrap instance has cluster administration tools; Jenkins is namespace-scoped.

Session Manager browser shells do not directly expose private HTTP dashboards. Do not open administrative ports, enable SSH or add an administrative gateway. Never print credentials or secrets. During destroy preparation the application and private browser links and formatted summary are omitted.

## Existing deployment update

Review a normal Terraform plan with the original inputs. This output-only change should introduce output changes, not resource creates, updates or deletes. Do not apply if unexpected resource changes appear. An approved apply is required to persist new outputs in Terraform state; running `terraform output` alone does not update state. A push to the watched feature branch can independently trigger a Jenkins build.

## Secure browser launcher

From the project root, with the existing Python virtual environment, Boto3 credentials for the deployment account and Session Manager plugin 1.2.536.0 or newer:

```powershell
python scripts/open-dashboard.py grafana
python scripts/open-dashboard.py all
```

Choose one command; keep its terminal open. Use Ctrl+C to terminate the tunnels. Use `--no-browser` to print URLs without opening browser tabs, or `--minutes 15` to request a shorter session (default 30, maximum 60). Remote Kubernetes forwards are bounded from their own start times and may expire earlier than the final local timer when opening all dashboards. Restart the launcher if a session or pod connection expires. Ports must be free locally. The launcher verifies STS account identity and Terraform deployment metadata, uses only loopback destinations, and requests SSM port forwarding to Jenkins or the bootstrap instance. Kubernetes forwards run with the existing private bootstrap context and an explicit timeout. The Session Manager plugin receives the short-lived session response through its child environment, never command-line arguments.

The operator needs permissions for STS identity, SSM StartSession/TerminateSession/DescribeSessions, SendCommand/GetCommandInvocation/CancelCommand on the appropriate managed instances and documents. Run Command grants powerful administrative access: do not grant it broadly to untrusted users. Use existing authorized operator credentials; this change does not modify IAM. The launcher checks HTTP availability; it does not bypass dashboard authentication. Obtain Grafana/Jenkins/SonarQube credentials privately from the authorized administrator; never commit or share them. Prometheus and Alertmanager rely on the private tunnel boundary. SSM cancellation is best effort; remote forwards also have explicit timeouts. If cleanup reports a warning, inspect active sessions and commands in the AWS console before teardown.

The launcher is a local script, not a bootstrap asset. This update does not change resource definitions or user data. Apply the reviewed output-only summary change to display the new launcher hint. Live Windows plugin connectivity and dashboard logins must still be verified.

## Interactive Windows credential menu

Install the local dependency once in the project virtual environment:

```powershell
python -m pip install cryptography
python scripts/open-dashboard.py all --minutes 60
```

On an interactive Windows terminal, the launcher lists URLs, usernames and masked password placeholders. Press 1 for Jenkins, 2 for SonarQube, 3 for Grafana (only if that dashboard is open), 4 to show URLs, or 0 to close the tunnels. No Enter is required. The username is admin for the three password-protected services. Paste the copied password into the browser within 30 seconds. The launcher attempts to clear it after 30 seconds or on exit, without erasing a newer clipboard item. Use Ctrl+C as before. Use --no-credentials for the original tunnel-only behavior; non-interactive or non-Windows use remains tunnel-only.

Passwords are retrieved only on explicit selection, not at startup. The existing authorized operator SSM Run Command permission reads the generated password from its existing protected source and encrypts it using OpenSSL RSA-OAEP with a fresh 3072-bit public key and SHA-256. Only the public key and ciphertext enter SSM command metadata/output. CloudWatch command output is disabled and no S3 output is requested. The private key stays in local process memory; no secret files, command arguments, Terraform state or password printing are used. This requires OpenSSL on the existing Linux hosts and kubectl on the bootstrap host. It does not change IAM, user data or AWS resources. Do not enable debug logging or shell tracing when handling credentials.

Windows clipboard history and cloud synchronization exclusion formats are set before the password. This is best effort, not protection against malicious or third-party clipboard readers, memory inspection, browser password saving, or abrupt process termination. If cleanup cannot be confirmed, overwrite the clipboard manually. Prefer a trusted local workstation. Existing remote administrators can already read the underlying secrets; this is not a replacement for least privilege. The encrypted SSM response can remain in command history, and no plaintext passwords should be sent there. No new persistent AWS secret store is introduced. Offline tests cover actual OpenSSL encryption/decryption and mocked clipboard operations; real Windows clipboard behavior and live credential authentication still require validation.

## Verified tunnel cleanup

On exit, the launcher attempts to terminate only its own SSM sessions and cancel only its own temporary port-forward commands. It then checks active session listings and command invocation status with bounded retries. An already-closed session is not treated as a failure if the active listing confirms its absence. Unknown states, missing status permissions and still-active resources remain warnings. A terminal Run Command status confirms the command ended, not independently that every child process stopped; remote forwards also have explicit timeouts. Other operator sessions are never terminated. Live cleanup verification remains required.
