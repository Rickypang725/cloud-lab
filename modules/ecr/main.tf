# ============================================================
# 任務 M2.3：ECR Repository —— Repo 2 M2a Dockerfile 的 push 目標
# ============================================================
resource "aws_ecr_repository" "app" {
  name                 = "cloudlab-dev-app"
  image_tag_mutability = "MUTABLE"  # dev：重推同 tag 是日常；prod 應 IMMUTABLE（supply chain 防竄改）
  force_delete         = true       # dev 便利：有映像也能 terraform destroy；prod 不開（防呆）

  # basic scanning，免費；enhanced（inspector）按映像掃描計費，dev 不開
  image_scanning_configuration { 
    scan_on_push = true
  }

  # 不寫 encryption_configuration = 用 AWS 管理的 AES256（免費）；
  # KMS customer key 多 US$1/key-月＋API 調用費，dev 用不到 key 控制，否決。
  tags = {
    Name        = "cloudlab-dev-ecr-app"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-3"
    Component   = "ecr-repo"
  }
}

# 映像只增不刪會無限累積儲存費（US$0.10/GB-月）；留最近 5 個，老的自動清
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 5 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}