# Values live in terraform.tfvars, which is gitignored: account id, zone id and the
# private domain must not appear in this public repository.

variable "account_id" {
  description = "Cloudflare account id that owns the tunnel"
  type        = string
}

variable "zone_id" {
  description = "Cloudflare zone id of the domain the hostname belongs to"
  type        = string
}

variable "hostname" {
  description = "Public hostname for the landing page served from EKS (full name, e.g. eks-airline.example.com)"
  type        = string
}

variable "airlive_hostname" {
  description = "Public hostname for the airlive map (gold-dashboard) served from EKS (full name)"
  type        = string
}
