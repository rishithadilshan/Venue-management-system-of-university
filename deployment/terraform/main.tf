# Get the latest Ubuntu 24.04 LTS AMI

data "aws_ssm_parameter" "ubuntu_ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

# Get default VPC

data "aws_vpc" "default" {
  default = true
}

# Get a public subnet

data "aws_subnets" "default" {

  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Create EC2 instance

resource "aws_instance" "uvms_server" {

  ami           = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type = var.instance_type

  key_name = var.key_name

  vpc_security_group_ids = [
    aws_security_group.uvms_sg.id
  ]

  subnet_id = data.aws_subnets.default.ids[0]

  associate_public_ip_address = true

  root_block_device {
    volume_size           = var.root_volume_size
    volume_type           = "gp3"
    delete_on_termination = true
  }

  user_data = <<-EOF
    #!/bin/bash

    set -eux

    apt-get update

    apt-get install -y \
      ca-certificates \
      curl \
      gnupg \
      openssh-server

    install -m 0755 -d /etc/apt/keyrings

    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
      -o /etc/apt/keyrings/docker.asc

    chmod a+r /etc/apt/keyrings/docker.asc

    . /etc/os-release

    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
      > /etc/apt/sources.list.d/docker.list

    apt-get update

    apt-get install -y \
      docker-ce \
      docker-ce-cli \
      containerd.io \
      docker-buildx-plugin \
      docker-compose-plugin

    systemctl enable docker
    systemctl start docker

    usermod -aG docker ubuntu

    systemctl enable ssh
    systemctl start ssh

  EOF

  tags = {
    Name    = "${var.project_name}-server"
    Project = "UVMS"
  }

  depends_on = [
    aws_security_group.uvms_sg
  ]
}