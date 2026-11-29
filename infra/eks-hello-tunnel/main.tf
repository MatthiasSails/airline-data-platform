# Cloudflare side of the EKS hello-world showcase: a tunnel whose connector (cloudflared)
# runs as pods inside the EKS cluster, an ingress rule pointing at the landing page's
# cluster-internal Service, and the public DNS name.
#
# The Kubernetes side (cloudflared Deployment, landing page) lives in k8s/hello/.

# The tunnel itself. config_src = "cloudflare" makes it remotely managed: the ingress
# rules come from Cloudflare (the resource below), not from a file inside the pod.
resource "cloudflare_zero_trust_tunnel_cloudflared" "eks_hello" {
  account_id = var.account_id
  name       = "airline-eks-hello"
  config_src = "cloudflare"
}

# Ingress: public hostname -> landing Service, resolved by CoreDNS inside the cluster.
# The catch-all 404 rule must stay last.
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

# A tunnel route alone serves nothing: the hostname also needs a proxied CNAME
# pointing at <tunnel-id>.cfargotunnel.com.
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

# The connector token cloudflared needs to join the tunnel. Read once and piped
# straight into a Kubernetes Secret (see README) -- never printed or committed.
data "cloudflare_zero_trust_tunnel_cloudflared_token" "eks_hello" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.eks_hello.id
}
