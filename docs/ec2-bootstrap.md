# Jenkins EC2 bootstrap

The automated root stack selects an eligible x86_64 instance with at least 8 GiB RAM and two vCPUs. Ubuntu 24.04, encrypted 50 GiB gp3 root storage, IMDSv2 and no inbound rules are used. The separate private bootstrap host handles cluster administration.

Terraform embeds the Jenkins installation scripts in compressed user data, checks the 16 KiB limit and writes deployment-specific configuration to /etc/devops/deployment.json. Setup installs Java 21, Maven, Git, Docker, Jenkins, Python Boto3, kubectl, Helm, Kustomize, SonarQube and Trivy on EC2. See [Jenkins automation](jenkins-automation.md).

Use the [AWS console Session Manager](secure-browser-access.md) browser shell. Inspect cloud-init and the bootstrap log without printing secrets:

    sudo cloud-init status --long
    sudo tail -n 100 /var/log/devops-bootstrap.log
    sudo test -f /var/log/devops-bootstrap-success
    sudo systemctl status jenkins

Jenkins Docker access is root-equivalent. Package and plugin compatibility, authenticated readiness and logging require live verification. Instance replacement deletes the root volume; preserve required data first. SonarQube's embedded database is demonstration-only.

## Initialization failure handling

Both cloud-init entry points acquire an exclusive nonblocking host lock before clearing status markers. APT uses bounded download retries, network timeouts and package lock waits. The scripts identify the failing stage without enabling shell tracing. Jenkins setup has a 90-minute overall limit; EKS package installation, cluster tools, add-ons and monitoring phases have separate limits. Successful markers are written only after existing readiness verification succeeds. Monitoring failure is distinct from EKS initialization failure. Do not rerun an entire partially completed bootstrap automatically: inspect the stage and logs using authorized Session Manager access, then perform reviewed recovery. No live failure recovery is yet verified.
