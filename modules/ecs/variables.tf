variable "ecr_repository_arn" { type = string }
variable "vpc_id_sg" { type = string }   # M2.4c SG 需要 VPC id
# M2.6 才追加 vpc_endpoints_sg_id / s3_prefix_list_id——不是偷懶：root 那時才傳得進來
#（vpc module 的這兩個 output 是 M2.6 才建的，提前引用會「Reference to undeclared output」）
# 不需要 log_group_arn 變數：log group 就在本模組內，policy 直接引用同模組 resource
variable "vpc_endpoints_sg_id" { type = string }   # M2.6b：任務出站 → endpoint SG
variable "s3_prefix_list_id" { type = string }     # M2.6b：gateway endpoint 無 ENI，只能用 prefix list
variable "alb_sg_id" { type = string }   # M2.8：任務 ingress 來源 SG（ALB SG）
