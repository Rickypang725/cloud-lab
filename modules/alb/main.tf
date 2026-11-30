# ============================================================
# 任務 M2.5a：ALB Security Group —— HTTP 只從 admin /32（拍板決策）
# ============================================================
# ⚠️ 2026-11-26 修正：本 SG 全部規則走 inline block，不用 aws_security_group_rule 資源。
# 實測教訓：inline egress = [] 與 rule 資源混用同一個 SG 會無限翻轉——refresh 把
# rule 資源建的規則讀回 SG 的 inline 屬性，terraform 視為「config 說空、實際有」
# 而每輪 plan 都要清掉它，rule 資源下輪又建回來。一個 SG 只能選一種管理風格：
# 要「預設拒絕＋顯式放行」同屏可審，就全部 inline（與 M2.6 fargate SG 同款）。
resource "aws_security_group" "alb" {
  name        = "cloudlab-dev-sg-alb"
  description = "ALB: HTTP from admin IP only (dev)"
  vpc_id      = var.vpc_id

  ingress {
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = [var.admin_cidr]   # /32 白名單，與 SSH 同規則
    description = "HTTP from admin IP"
  }
  # 出站 SG-to-SG 到 fargate tasks SG（M2.4c 已建）——不對全網際網路開放。
  # port 先放 80–65535：task 監聽 port 是 Repo 2 的知識；M2b 定案後收窄成單一 port（獨立 commit）。
  # 不用 0–65535/-1：避開特權埠與非 TCP，最小驚訝原則。
    egress {
        protocol        = "tcp"
        from_port       = 80
        to_port         = 65535
        security_groups = [var.fargate_tasks_sg_id]
        description     = "ALB to fargate tasks SG (app port pinned in M2b)"
    }
    
    tags = {
    Name        = "cloudlab-dev-sg-alb"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-5"
    Component   = "alb"
  }
}

# ============================================================
# 任務 M2.5b：Application Load Balancer
# ============================================================
resource "aws_lb" "app" {
  name               = "cloudlab-dev-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = [var.public_subnet_a_id, var.public_subnet_b_id]  # ≥2 AZ 硬性門檻
  security_groups    = [aws_security_group.alb.id]
  drop_invalid_header_fields = true   # HTTP desync 防線（AWS Security Hub ELB.4）；惡意 header 直接 drop

  # 刻意不開 access_logs（要 S3 bucket＋請求計費；audit 需求真出現時再加，屆時獨立 commit）
  tags = {
    Name        = "cloudlab-dev-alb"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-5"
    Component   = "alb"
  }
}

# ============================================================
# 任務 M2.5c：Listener —— default 給 fixed-response 503
# ============================================================
# 為什麼不建 target group：TG 的 port／health check 是「應用」的知識（Repo 2 的
# task 監聽哪個 port、什麼算健康），平台層不越界。平台交付「入口＋明示的未就緒」，
# Repo 2 M2b 建立自己的 TG＋listener rule（path/host 條件）接上來。
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "503 Service Unavailable" # 泛用訊息：不洩漏 repo 架構／路由計劃等內部資訊（資訊收集面最小化）
      status_code  = "503"
    }
  }
}