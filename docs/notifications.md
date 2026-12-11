# Optional Jenkins email notifications

Terraform creates one deployment-specific SNS topic, an email subscription and a Jenkins IAM inline policy restricted to publishing to that topic. Jenkins uses the EC2 role through Boto3; no SMTP password, AWS CLI or long-lived application key is needed.

For a fresh deployment, run `terraform plan` or `terraform apply` normally. Terraform prompts for both required inputs: enter true and your recipient email to enable notifications, or false and none to disable them. Terraform prompts independently, so the email prompt also appears when disabled. Automated callers can supply the same inputs through local TF_VAR environment variables.

Keep these same noncredential inputs for subsequent plans, including preparation and final destruction. Saved plans retain non-ephemeral inputs. The email is marked sensitive in Terraform but is stored in state and may be in saved plans and SNS configuration; protect those files and never commit them. Do not change notification configuration during destruction.

Open the Amazon SNS subscription confirmation email and confirm it. Until then SNS may accept publications without sending email. The initial build may finish before confirmation; trigger another reviewed build after confirmation. Deleting and recreating the stack requires a new confirmation.

The Jenkins cleanup post-action publishes one best-effort final notification after archival and cleanup, with result, last reached stage, failure category, build number, commit, UTC time and verified application hostname when available. It does not send credentials or raw scanner logs. Notification errors are logged without changing the build result. Checkout failures before the helper is available, an unavailable Jenkins agent, and infrastructure/bootstrap failures may not send notifications. SNS acceptance is not proof of delivery.

## Acceptance

1. Confirm the SNS subscription and check the topic is deployment-scoped.
2. Run a successful build, verify one email and the application URL.
3. In a controlled test build, trigger a quality gate or scan failure and verify the failure category; restore the reviewed source afterward.
4. Verify that a publish failure does not mask the pipeline result.
5. Confirm no notification resources remain after authorized destruction. Retain the original configuration inputs for the guarded plan.

CI uses mocked SNS calls; actual email delivery requires live AWS testing.
