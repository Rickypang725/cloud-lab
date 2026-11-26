output "cluster_arn" { value = aws_ecs_cluster.main.arn }
output "cluster_name" { value = aws_ecs_cluster.main.name }
output "execution_role_arn" { value = aws_iam_role.ecs_execution.arn }
output "log_group_name" { value = aws_cloudwatch_log_group.ecs.name }
output "fargate_tasks_sg_id" { value = aws_security_group.fargate_tasks.id }  # M2.5 ALB 出站要引用

