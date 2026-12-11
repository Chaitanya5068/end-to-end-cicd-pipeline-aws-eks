#!/bin/bash
set -euo pipefail
umask 077
# Fresh disposable EC2 only. Never print credentials.
install -d -m 0700 /etc/devops/secrets
install -d -o jenkins -g jenkins -m 0700 /var/lib/jenkins/secrets/devops
python3 - <<'PY'
import pathlib, secrets
for name in ("admin", "sonar-admin", "webhook"):
    p = pathlib.Path("/etc/devops/secrets") / name
    if not p.exists():
        p.write_text("Aa1!" + secrets.token_hex(32) if name == "sonar-admin" else secrets.token_hex(32))
PY
python3 - <<'PY'
import json, pathlib, urllib.request, urllib.parse, urllib.error, base64, time, subprocess, ipaddress
root = pathlib.Path("/etc/devops/secrets")
base = "http://127.0.0.1:9000"
password = (root/"sonar-admin").read_text()
def api(path, password, data=None):
    req = urllib.request.Request(base+path, data=None if data is None else urllib.parse.urlencode(data).encode())
    req.add_header("Authorization", "Basic "+base64.b64encode(("admin:"+password).encode()).decode())
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            return json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"SonarQube API {path.split(chr(63))[0]}: HTTP {exc.code}") from None
for i in range(90):
    try:
        if api("/api/system/status", password).get("status") == "UP":
            break
    except Exception:
        pass
    time.sleep(10)
else:
    raise SystemExit("SonarQube readiness timeout")
if not api("/api/authentication/validate", password).get("valid"):
    api("/api/users/change_password", "admin", {"login":"admin","previousPassword":"admin","password":password})
if not api("/api/authentication/validate", password).get("valid"):
    raise SystemExit("SonarQube authentication failed")
# The dedicated server uses an explicit gate for code quality and security.
gate_name = "DevOps Quality Gate"
gates = api("/api/qualitygates/list", password)["qualitygates"]
if not any(g["name"] == gate_name for g in gates):
    api("/api/qualitygates/create", password, {"name":gate_name})
gate_query = "/api/qualitygates/show?" + urllib.parse.urlencode({"name":gate_name})
expected = {
    "new_reliability_rating": ("GT", "1"),
    "new_security_rating": ("GT", "1"),
    "new_maintainability_rating": ("GT", "1"),
    "new_security_hotspots_reviewed": ("LT", "100"),
}
conditions = api(gate_query, password).get("conditions", [])
for condition in conditions:
    metric = condition["metric"]
    if metric not in expected or (condition["op"], str(condition["error"])) != expected[metric]:
        api("/api/qualitygates/delete_condition", password, {"id":condition["id"]})
conditions = api(gate_query, password).get("conditions", [])
for metric, (op, threshold) in expected.items():
    if not any(c["metric"] == metric for c in conditions):
        api("/api/qualitygates/create_condition", password, {"gateName":gate_name,"metric":metric,"op":op,"error":threshold})
actual = {c["metric"]:(c["op"],str(c["error"])) for c in api(gate_query, password)["conditions"]}
if actual != expected:
    raise SystemExit("SonarQube quality gate configuration mismatch")
api("/api/qualitygates/set_as_default", password, {"name":gate_name})
token = root/"sonar-token"
if not token.exists():
    token.write_text(api("/api/user_tokens/generate", password, {"name":"devops-jenkins"})["token"])
# Restrict webhook access to the actual Docker host gateway.
gateway = subprocess.check_output(["docker", "exec", "sonarqube", "getent", "ahostsv4", "host.docker.internal"], text=True, timeout=15)
addresses = {ipaddress.IPv4Address(line.split()[0]) for line in gateway.splitlines() if line.strip()}
if len(addresses) != 1:
    raise SystemExit("Ambiguous SonarQube webhook gateway")
address = addresses.pop()
if not any(address in ipaddress.IPv4Network(net) for net in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
    raise SystemExit("SonarQube webhook gateway must be private")
api("/api/settings/set", password, {"key":"sonar.validateWebhooks.allowedAddresses","values":str(address)})
hooks = api("/api/webhooks/list", password).get("webhooks", [])
if not any(h["name"] == "devops-jenkins" for h in hooks):
    api("/api/webhooks/create", password, {"name":"devops-jenkins","url":"http://host.docker.internal:8080/sonarqube-webhook/","secret":(root/"webhook").read_text()})
PY
for name in admin sonar-token webhook; do
    install -o jenkins -g jenkins -m 0600 "/etc/devops/secrets/$name" "/var/lib/jenkins/secrets/devops/$name"
done
# Plugin manager resolves compatible dependencies against installed Jenkins WAR.
curl -fsSL --retry 3 https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/2.13.2/jenkins-plugin-manager-2.13.2.jar -o /tmp/jenkins-plugin-manager.jar
systemctl stop jenkins
java -jar /tmp/jenkins-plugin-manager.jar --war /usr/share/java/jenkins.war --plugin-download-directory /var/lib/jenkins/plugins --plugins configuration-as-code workflow-aggregator workflow-job pipeline-model-definition git credentials-binding junit sonar
chown -R jenkins:jenkins /var/lib/jenkins/plugins
rm -f /tmp/jenkins-plugin-manager.jar
install -d -o jenkins -g jenkins -m 0750 /var/lib/jenkins/init.groovy.d
cat > /var/lib/jenkins/devops-casc.yaml <<'YAML'
jenkins:
  numExecutors: 1
  mode: NORMAL
  securityRealm:
    local:
      allowsSignup: false
      users:
        - id: admin
          password: "${file:/var/lib/jenkins/secrets/devops/admin}"
  authorizationStrategy:
    loggedInUsersCanDoAnything:
      allowAnonymousRead: false
credentials:
  system:
    domainCredentials:
      - credentials:
          - string:
              scope: GLOBAL
              id: sonarqube-token
              secret: "${file:/var/lib/jenkins/secrets/devops/sonar-token}"
          - string:
              scope: GLOBAL
              id: sonarqube-webhook-secret
              secret: "${file:/var/lib/jenkins/secrets/devops/webhook}"
unclassified:
  sonarGlobalConfiguration:
    installations:
      - name: SonarQube
        serverUrl: http://127.0.0.1:9000
        credentialsId: sonarqube-token
YAML
chown jenkins:jenkins /var/lib/jenkins/devops-casc.yaml
chmod 0600 /var/lib/jenkins/devops-casc.yaml
cat > /var/lib/jenkins/init.groovy.d/devops-job.groovy <<'GROOVY'
import jenkins.model.Jenkins
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import hudson.plugins.git.GitSCM
import groovy.json.JsonSlurperClassic
def j = Jenkins.get()
def job = j.getItem('devops-platform')
if (job == null) {
    job = j.createProject(WorkflowJob, 'devops-platform')
    def scm = new GitSCM('https://github.com/Chaitanya5068/end-to-end-cicd-pipeline-aws-eks.git')
    def branch = new JsonSlurperClassic().parse(new File('/etc/devops/deployment.json')).repository_branch
    if (!(branch ==~ /[A-Za-z0-9][A-Za-z0-9._\/-]{0,199}/) || branch.contains('..') || branch.contains('//') || branch.endsWith('/') || branch.endsWith('.')) {
        throw new IllegalArgumentException('Invalid SCM branch')
    }
    scm.branches = [new hudson.plugins.git.BranchSpec('refs/heads/' + branch)]
    def definition = new CpsScmFlowDefinition(scm, 'Jenkinsfile')
    definition.setLightweight(true)
    job.definition = definition
    job.setDisabled(true)
    job.save()
}
GROOVY
chown jenkins:jenkins /var/lib/jenkins/init.groovy.d/devops-job.groovy
cat > /etc/systemd/system/jenkins.service.d/automation.conf <<'EOF'
[Service]
Environment="CASC_JENKINS_CONFIG=/var/lib/jenkins/devops-casc.yaml"
Environment="JAVA_OPTS=-Djava.awt.headless=true -Djenkins.install.runSetupWizard=false -Xms256m -Xmx1024m"
EOF
systemctl daemon-reload
systemctl restart jenkins
python3 - <<'PY'
import base64, pathlib, urllib.request, json, time
password = pathlib.Path("/etc/devops/secrets/admin").read_text()
for i in range(90):
    try:
        req = urllib.request.Request("http://127.0.0.1:8080/job/devops-platform/api/json")
        req.add_header("Authorization", "Basic "+base64.b64encode(("admin:"+password).encode()).decode())
        with urllib.request.urlopen(req, timeout=5) as response:
            if json.load(response).get("name") == "devops-platform":
                break
    except Exception:
        pass
    time.sleep(5)
else:
    raise SystemExit("Authenticated Jenkins job readiness failed")
PY
touch /etc/devops/secrets/jenkins-ready
echo "Jenkins and SonarQube configured; pipeline disabled until EKS readiness."
