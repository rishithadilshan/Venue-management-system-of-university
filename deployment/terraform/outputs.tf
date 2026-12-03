output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.uvms_server.id
}

output "public_ip" {
  description = "EC2 public IP address"
  value       = aws_instance.uvms_server.public_ip
}

output "public_dns" {
  description = "EC2 public DNS"
  value       = aws_instance.uvms_server.public_dns
}

output "ssh_command" {
  description = "SSH connection command"
  value       = "ssh ubuntu@${aws_instance.uvms_server.public_ip}"
}