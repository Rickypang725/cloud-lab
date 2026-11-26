# ============================================================
# 任務 M2.2：CloudWatch Log Group —— ECS 容器日誌的落點
# ============================================================
# retention 7 天：dev 日誌的價值隨時間急遽衰減，無限保留是純成本。
# （CloudWatch 計費 = 擷取 US$0.50/GB + 儲存 US$0.03/GB-月，retention 是儲存費的總開關）
resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/cloudlab-dev"
  retention_in_days = 7

  tags = {
    Name        = "cloudlab-dev-log-group-ecs"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-2"
    Component   = "ecs-cluster"
  }
}