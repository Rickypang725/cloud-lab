variable "vpc_id" { type = string }
variable "public_subnet_a_id" { type = string }
variable "public_subnet_b_id" { type = string }
variable "admin_cidr" { type = string }
variable "fargate_tasks_sg_id" { type = string }   # 出站 SG-to-SG 目標（M2.4c 建的 SG）