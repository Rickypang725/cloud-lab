output "vpc_id" { value = aws_vpc.this.id }
output "public_subnet_a_id" { value = aws_subnet.public_a.id }
output "public_subnet_b_id" { value = aws_subnet.public_b.id }
output "private_subnet_a_id" { value = aws_subnet.private_a.id }
output "vpc_endpoints_sg_id" { value = aws_security_group.vpc_endpoints.id }
output "s3_prefix_list_id" { value = data.aws_prefix_list.s3.id }