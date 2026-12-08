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

# ============================================================
# 任務 M2.4a：ECS Cluster —— Repo 2 M2b Fargate service 的落點
# ============================================================
resource "aws_ecs_cluster" "main" {
  name = "cloudlab-dev"

  # containerInsights：basic 免費（只收指標），enhanced 按 pod 計費，dev 不開
  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name        = "cloudlab-dev-ecs-cluster"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-4"
    Component   = "ecs-cluster"
  }
}

# ============================================================
# 任務 M2.4b：Task Execution Role —— 對照 AWS managed policy 的 wildcard，逐條收窄
# ============================================================
# 用途：Fargate agent 拉映像（ECR）＋寫容器日誌（CloudWatch）時扮演的角色。
# AWS 有現成的 managed policy「AmazonECSTaskExecutionRolePolicy」（ecr:* + logs:* 全開），
# 用它當然最快——但 wildcard 權限與我們 repo 的 least-privilege 鐵律矛盾，
# 所以自訂 policy：每條 action 列出、resource 收窄到具體 ARN。
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

data "aws_iam_policy_document" "ecs_tasks_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    # confused deputy 防線：同帳號來源＋指定具體資源；SourceArn 在 M2b service 定義後再收窄
    condition {
    
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:ecs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:*"]
    }
  }
}

# role name 寫死（不讓 terraform 隨機後綴）：權限 JSON 裡 PassRole 要指到固定 ARN
resource "aws_iam_role" "ecs_execution" {
  name               = "cloudlab-dev-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume.json

  tags = {
    Name        = "cloudlab-dev-ecs-execution"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-4"
  }
}

data "aws_iam_policy_document" "ecs_execution" {
  # ecr:GetAuthorizationToken 是唯一的例外：AWS 文件明定它只支援 resource "*"
  #（token 是帳號級資源，無法掛到單一 repo）——收窄不了的理由寫在這裡，不算偷懶。
  statement {
    sid       = "EcrAuthToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # 這三條支援 resource 級 scoping，收窄到本 repo ARN——managed policy 是全帳號的 *
  statement {
    sid    = "EcrPullScopedToRepo"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = [var.ecr_repository_arn]
  }

  # 日誌寫入收窄到 M2.2 建的 log group；stream 的 ARN = log-group ARN + ":*"
  # ⚠️ 這裡直接引用同模組的 aws_cloudwatch_log_group.ecs.arn，不用變數傳——
  # log group 就在本模組內，繞變數反而是多餘耦合（見下方「審查修正」）
  statement {
    sid    = "LogsScopedToGroup"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.ecs.arn}:*"]
  }
}

resource "aws_iam_role_policy" "ecs_execution" {
  name   = "cloudlab-dev-ecs-execution-policy"
  role   = aws_iam_role.ecs_execution.id
  policy = data.aws_iam_policy_document.ecs_execution.json
}

# ── 任務 M2.4c：Fargate Tasks SG（預設拒絕） ──────────────────────────
# 為什麼 SG 前移到這裡（2026-11-24 安全審查修正）：M2.5 的 ALB 出站要用 SG-to-SG 引用
# 它——若留到 M2.6 才建，M2.5 的 reference 會指向不存在的資源（審查報告沒處理這個順序耦合）。
# egress = []：AWS 建 SG 時會偷偷附 allow-all 出站，空列表把它移除（預設拒絕）。
# M2.6 再用 inline egress blocks 補顯式放行——egress=[] 之後補 blocks 是標準模式，無衝突。
resource "aws_security_group" "fargate_tasks" {
  name        = "cloudlab-dev-sg-fargate-tasks"
  description = "Fargate tasks SG - attached by app repo (repo 2) task definition"
  vpc_id      = var.vpc_id_sg

  tags = {
    Name   = "cloudlab-dev-sg-fargate-tasks"
    UsedBy = "repo2-m2b"
  }
}

# ============================================================
# 任務 M2.8：fargate SG 全部改 standalone rules——允許與 ALB SG 雙向引用
# ============================================================
resource "aws_security_group_rule" "fargate_ingress_alb" {
  type                     = "ingress"
  security_group_id        = aws_security_group.fargate_tasks.id
  protocol                 = "tcp"
  from_port                = 8080
  to_port                  = 8080
  source_security_group_id = var.alb_sg_id
  description              = "HTTP 8080 from ALB SG only"
}

resource "aws_security_group_rule" "fargate_egress_endpoints" {
  type                     = "egress"
  security_group_id        = aws_security_group.fargate_tasks.id
  protocol                 = "tcp"
  from_port                = 443
  to_port                  = 443
  source_security_group_id = var.vpc_endpoints_sg_id
  description              = "HTTPS to VPC interface endpoints (ECR api/dkr, logs)"
}

resource "aws_security_group_rule" "fargate_egress_s3" {
  type              = "egress"
  security_group_id = aws_security_group.fargate_tasks.id
  protocol          = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_ids   = [var.s3_prefix_list_id]
  description       = "HTTPS to S3 via gateway endpoint (ECR image layers)"
}
