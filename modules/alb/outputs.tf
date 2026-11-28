output "alb_arn" { value = aws_lb.app.arn }
output "alb_dns_name" { value = aws_lb.app.dns_name }
output "alb_sg_id" { value = aws_security_group.alb.id }
output "http_listener_arn" { value = aws_lb_listener.http.arn }