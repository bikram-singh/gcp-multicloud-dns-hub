# AWS spoke: a VPC with a BIND9 DNS server authoritative for aws.<domain>,
# reachable from the hub over a Site-to-Site VPN (BGP).

locals {
  aws_domain      = "${var.aws_subdomain}.${var.domain}"
  forward_domains = [for s in var.forward_subdomains : "${s}.${var.domain}"]

  # With the app page enabled, app.<aws domain> points at this server itself.
  zone_records = merge(var.records, var.enable_app_page ? { app = var.dns_vm_ip } : {})
}

# ---------------------------------------------------------------------------
# Network. A public subnet with an internet gateway is used only so the server can
# install BIND. No inbound rule opens it to the internet, and there is no NAT gateway
# (a NAT gateway would cost about $0.045 per hour).
# ---------------------------------------------------------------------------
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "aws-spoke-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "aws-spoke-igw" }
}

resource "aws_subnet" "dns" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  availability_zone       = var.aws_az
  map_public_ip_on_launch = true

  tags = { Name = "aws-spoke-dns-subnet" }
}

resource "aws_route_table" "this" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "aws-spoke-rt" }
}

resource "aws_route_table_association" "dns" {
  subnet_id      = aws_subnet.dns.id
  route_table_id = aws_route_table.this.id
}

resource "aws_security_group" "dns" {
  name        = "aws-spoke-dns"
  description = "DNS from the hub and Cloud DNS only"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "DNS udp from Cloud DNS forwarding range, hub and this VPC"
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = [var.cloud_dns_source_range, "10.10.0.0/16", var.vpc_cidr]
  }

  ingress {
    description = "DNS tcp from Cloud DNS forwarding range, hub and this VPC"
    from_port   = 53
    to_port     = 53
    protocol    = "tcp"
    cidr_blocks = [var.cloud_dns_source_range, "10.10.0.0/16", var.vpc_cidr]
  }

  dynamic "ingress" {
    for_each = var.enable_app_page ? [1] : []
    content {
      description = "Dashboard page from the hub network"
      from_port   = 80
      to_port     = 80
      protocol    = "tcp"
      cidr_blocks = ["10.10.0.0/16"]
    }
  }

  ingress {
    description = "ICMP from private ranges"
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = ["10.0.0.0/8"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "aws-spoke-dns" }
}

# ---------------------------------------------------------------------------
# Access: Session Manager (browser shell in the EC2 console). No SSH port is opened.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "ssm" {
  name = "aws-spoke-dns-ssm"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name = "aws-spoke-dns-ssm"
  role = aws_iam_role.ssm.name
}

# ---------------------------------------------------------------------------
# BIND9 server on Ubuntu 24.04
# ---------------------------------------------------------------------------
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "dns" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.dns.id
  private_ip                  = var.dns_vm_ip
  vpc_security_group_ids      = [aws_security_group.dns.id]
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/bind.tftpl", {
    aws_domain       = local.aws_domain
    forward_domains  = local.forward_domains
    hub_forwarder_ip = var.hub_dns_forwarder_ip
    dns_vm_ip        = var.dns_vm_ip
    records          = local.zone_records
    enable_app_page  = var.enable_app_page
    app_py           = file("${path.module}/../app-assets/node_app.py")
    app_cloud        = "aws"
    app_label        = "AWS"
    app_vm           = "aws-dns"
    app_note         = "EC2 instance in an AWS VPC, reached over Site-to-Site VPN"
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 8
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "aws-dns" }

  # The SSM parameter always points at the newest Ubuntu image. Without this, every new
  # image Canonical publishes would make Terraform destroy and rebuild the running server.
  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_internet_gateway.this]
}
