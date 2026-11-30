# Q VM: instance, static IP and firewall rules.

resource "aws_lightsail_instance" "q_vm" {
  name              = var.instance_name
  availability_zone = var.availability_zone
  blueprint_id      = var.blueprint_id
  bundle_id         = var.bundle_id
  key_pair_name     = var.key_pair_name
  user_data         = file("${path.module}/user_data.sh")

  tags = {
    project     = "airline-data-platform"
    environment = "q"
    managed_by  = "terraform"
  }
}

# Keeps the IP across stop and start; free while attached to a running instance.
resource "aws_lightsail_static_ip" "q_vm" {
  name = "${var.instance_name}-ip"
}

resource "aws_lightsail_static_ip_attachment" "q_vm" {
  static_ip_name = aws_lightsail_static_ip.q_vm.name
  instance_name  = aws_lightsail_instance.q_vm.name
}

# Replaces Lightsail's default ports: 22 for SSH and 9001 for the Portainer agent, the
# latter from the production VM only. No web ports; cloudflared connects outbound.
resource "aws_lightsail_instance_public_ports" "q_vm" {
  instance_name = aws_lightsail_instance.q_vm.name

  port_info {
    protocol  = "tcp"
    from_port = 22
    to_port   = 22
  }

  port_info {
    protocol  = "tcp"
    from_port = 9001
    to_port   = 9001
    cidrs     = ["${var.prod_vm_ip}/32"]
  }
}
