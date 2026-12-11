"""Read an exact source section from the consolidated Terraform root."""
from pathlib import Path

SECTIONS = {
    "autoscaler.tf": "automation.tf",
    "preflight.tf": "main.tf",
    "cloudwatch-dashboard.tf": "monitoring.tf",
    "eks-bootstrap.tf": "platform.tf",
    "notifications.tf": "automation.tf",
    "platform-access.tf": "platform.tf",
    "disaster-recovery.tf": "automation.tf"
}


def terraform_section(root: Path, original: str) -> str:
    # Historical archive checkouts retain the original files.
    historical = root / original
    if historical.is_file():
        return historical.read_text(encoding="utf-8")
    target = root / SECTIONS[original]
    text = target.read_text(encoding="utf-8")
    start = f"# BEGIN SOURCE: {original}\n"
    end = f"# END SOURCE: {original}\n"
    if text.count(start) != 1 or text.count(end) != 1:
        raise AssertionError(f"Missing or duplicate Terraform section: {original}")
    return text.split(start, 1)[1].split(end, 1)[0]
