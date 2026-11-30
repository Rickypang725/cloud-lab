output "ec2_app_public_ip" {
  description = "SSH 目標；ssh -i ~/.ssh/cloudlab-dev ec2-user@<此 IP>"
  value       = module.vpc.ec2_app_public_ip   # 把子模組的輸出轉出口到 root
}
output "alb_dns_name" { value = module.alb.alb_dns_name }

# ===== Repo 2 (premium-financing-calculator) M2b 的 data source 接口 =====
output "pf_ecr_repository_url" { value = module.ecr.repository_url }
output "pf_ecs_cluster_arn" { value = module.ecs.cluster_arn }
output "pf_execution_role_arn" { value = module.ecs.execution_role_arn }
output "pf_alb_dns_name" { value = module.alb.alb_dns_name }
output "pf_http_listener_arn" { value = module.alb.http_listener_arn }
output "pf_fargate_tasks_sg_id" { value = module.ecs.fargate_tasks_sg_id }
output "pf_private_subnet_id" { value = module.vpc.private_subnet_a_id }