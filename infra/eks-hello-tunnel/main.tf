# Cloudflare tunnel for the EKS cluster: the tunnel, its ingress rules and the DNS records.
# The connector runs as pods (k8s/hello/cloudflared.yaml).

# Remotely managed: the ingress rules below live in Cloudflare, not in the pod.
resource "cloudflare_zero_trust_tunnel_cloudflared" "eks_hello" {
  account_id = var.account_id
  name       = "airline-eks-hello"
  config_src = "cloudflare"
}

# Public hostname to cluster Service; the catch-all 404 rule stays last.
resource "cloudflare_zero_trust_tunnel_cloudflared_config" "eks_hello" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id

  config = {
    ingress = [
      {
        hostname = var.hostname
        service  = "http://landing.default.svc.cluster.local:80"
      },
      {
        hostname = var.airlive_hostname
        service  = "http://gold-dashboard.default.svc.cluster.local:8050"
      },
      {
        service = "http_status:404"
      },
    ]
  }
}

# Each hostname also needs a proxied CNAME to <tunnel-id>.cfargotunnel.com.
resource "cloudflare_dns_record" "eks_hello" {
  zone_id = var.zone_id
  name    = var.hostname
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1 # 1 = "automatic", required for proxied records
  comment = "EKS hello-world showcase (infra/eks-hello-tunnel)"
}

resource "cloudflare_dns_record" "eks_airlive" {
  zone_id = var.zone_id
  name    = var.airlive_hostname
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "EKS hello-world: airlive map (infra/eks-hello-tunnel)"
}

# Connector token, piped by up.sh into a Kubernetes Secret.
data "cloudflare_zero_trust_tunnel_cloudflared_token" "eks_hello" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id
}
