variable "name_prefix" {
  description = "Prefix for AWS resource names"
  type        = string
  default     = "devops"
}

variable "oidc_provider_arn" {
  description = "Existing EKS OIDC provider ARN"
  type        = string
}

variable "oidc_issuer_url" {
  description = "Existing EKS OIDC issuer URL"
  type        = string
}

variable "controller_namespace" {
  description = "AWS Load Balancer Controller namespace"
  type        = string
  default     = "kube-system"
}

variable "controller_service_account" {
  description = "AWS Load Balancer Controller service account"
  type        = string
  default     = "aws-load-balancer-controller"
}
