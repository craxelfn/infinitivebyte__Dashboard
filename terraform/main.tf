# ========================================== 
# Terraform Settings & Provider
# ========================================== 
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ========================================== 
# Variables
# ========================================== 
variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name applied to AWS resources"
  type        = string
  default     = "nextjs-app"
}

variable "instance_type" {
  description = "EC2 instance type for application servers"
  type        = string
  default     = "t3.small"
}

variable "instance_count" {
  description = "Number of EC2 instances to provision"
  type        = number
  default     = 3
}

variable "public_subnet_count" {
  description = "Number of public subnets to provision"
  type        = number
  default     = 3
}

variable "repository_url" {
  description = "Git repository containing the Next.js application"
  type        = string
  default     = "https://github.com/YOUR-USERNAME/YOUR-REPO.git"
}

variable "clerk_publishable_key" {
  description = "Clerk publishable key used by the frontend"
  type        = string
  sensitive   = true
}

variable "clerk_secret_key" {
  description = "Clerk secret key for server-side auth"
  type        = string
  sensitive   = true
}

variable "domain_name" {
  description = "Domain name for Route53 (must be a registered domain or hosted zone)"
  type        = string
  default     = "example.com"
}

variable "alb1_subdomain" {
  description = "Subdomain for first ALB"
  type        = string
  default     = "alb1"
}

variable "alb2_subdomain" {
  description = "Subdomain for second ALB"
  type        = string
  default     = "alb2"
}

# ========================================== 
# Data sources & locals
# ========================================== 
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  selected_azs = slice(
    data.aws_availability_zones.available.names,
    0,
    var.public_subnet_count,
  )
}

# ========================================== 
# VPC & Networking
# ========================================== 
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

resource "aws_subnet" "public" {
  count                   = var.public_subnet_count
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.${count.index + 1}.0/24"
  availability_zone       = local.selected_azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-subnet-${count.index + 1}"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count          = var.public_subnet_count
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ========================================== 
# Security Groups
# ========================================== 
resource "aws_security_group" "alb" {
  name        = "${var.project_name}-alb-sg"
  description = "Allow inbound HTTP traffic to ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-alb-sg"
  }
}

resource "aws_security_group" "instance" {
  name        = "${var.project_name}-instance-sg"
  description = "Allow traffic from ALB to app instances"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-instance-sg"
  }
}

# ========================================== 
# EC2 Instances (3 instances)
# ========================================== 
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

resource "aws_instance" "app" {
  count                  = var.instance_count
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public[count.index % var.public_subnet_count].id
  vpc_security_group_ids = [aws_security_group.instance.id]

  user_data = templatefile("${path.module}/userdata.sh.tpl", {
    repository_url         = var.repository_url
    clerk_publishable_key  = var.clerk_publishable_key
    clerk_secret_key       = var.clerk_secret_key
  })

  tags = {
    Name = "${var.project_name}-instance-${count.index + 1}"
  }
}

# ========================================== 
# Load Balancer 1
# ========================================== 
resource "aws_lb" "app1" {
  name               = "${var.project_name}-alb-1"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-alb-1"
  }
}

resource "aws_lb_target_group" "app1" {
  name     = "${var.project_name}-tg-1"
  port     = 3000
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = {
    Name = "${var.project_name}-tg-1"
  }
}

resource "aws_lb_target_group_attachment" "app1" {
  count            = var.instance_count
  target_group_arn = aws_lb_target_group.app1.arn
  target_id        = aws_instance.app[count.index].id
  port             = 3000
}

resource "aws_lb_listener" "http1" {
  load_balancer_arn = aws_lb.app1.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app1.arn
  }
}

# ========================================== 
# Load Balancer 2
# ========================================== 
resource "aws_lb" "app2" {
  name               = "${var.project_name}-alb-2"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-alb-2"
  }
}

resource "aws_lb_target_group" "app2" {
  name     = "${var.project_name}-tg-2"
  port     = 3000
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = {
    Name = "${var.project_name}-tg-2"
  }
}

resource "aws_lb_target_group_attachment" "app2" {
  count            = var.instance_count
  target_group_arn = aws_lb_target_group.app2.arn
  target_id        = aws_instance.app[count.index].id
  port             = 3000
}

resource "aws_lb_listener" "http2" {
  load_balancer_arn = aws_lb.app2.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app2.arn
  }
}

# ========================================== 
# Route53 Hosted Zone & DNS Records
# ========================================== 
data "aws_route53_zone" "main" {
  name         = var.domain_name
  private_zone = false
}

resource "aws_route53_record" "alb1" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "${var.alb1_subdomain}.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_lb.app1.dns_name
    zone_id                = aws_lb.app1.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "alb2" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "${var.alb2_subdomain}.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_lb.app2.dns_name
    zone_id                = aws_lb.app2.zone_id
    evaluate_target_health = true
  }
}

# ========================================== 
# Outputs
# ========================================== 
output "alb1_url" {
  description = "Public ALB 1 URL"
  value       = "http://${aws_lb.app1.dns_name}"
}

output "alb2_url" {
  description = "Public ALB 2 URL"
  value       = "http://${aws_lb.app2.dns_name}"
}

output "alb1_domain" {
  description = "ALB 1 Route53 domain"
  value       = "http://${aws_route53_record.alb1.fqdn}"
}

output "alb2_domain" {
  description = "ALB 2 Route53 domain"
  value       = "http://${aws_route53_record.alb2.fqdn}"
}

output "instance_ips" {
  description = "Public IPs for EC2 instances"
  value       = aws_instance.app[*].public_ip
}

output "route53_zone_id" {
  description = "Route53 Hosted Zone ID"
  value       = data.aws_route53_zone.main.zone_id
}