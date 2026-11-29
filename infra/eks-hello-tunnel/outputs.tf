output "tunnel_id" {
  value = cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id
}

output "url" {
  value = "https://${var.hostname}"
}

# Sensitive: only ever used as `terraform output -raw tunnel_token | kubectl ...`.
output "tunnel_token" {
  value     = data.cloudflare_zero_trust_tunnel_cloudflared_token.eks_hello.token
  sensitive = true
}
