resource "aws_vpc" "this" {
  cidr_block = var.cidr_block

  # 預設即 true，但顯式寫出：VPC 內啟用 Route53 Resolver，
  # EC2 才能解析 aws 服務 endpoint（如 ec2.ap-east-1.amazonaws.com）
  enable_dns_support = true

  # 預設 false，必開：讓有公網 IP 的資源拿到公有 DNS hostname；
  # 日後 NLB / VPC endpoint 依賴此行為
  enable_dns_hostnames = true

  tags = merge(var.tags, { Name = var.vpc_name })
}


# ============================================================
# 任務 2：Internet Gateway —— 僅建 IGW + attach，不動子網/路由表
# ============================================================


resource "aws_internet_gateway" "main" {
 # 1:1 attach 限制由 Terraform 在這個欄位強制執行：
 # 一個 aws_internet_gateway 只能綁定一個 VPC。
 # 用資源引用（而非硬編碼 vpc-0bedd1df8df698c8d）讓
 # 依賴圖驅動建立順序：VPC 先存在，IGW 才能 attach。
 vpc_id = aws_vpc.this.id


 tags = {
   Name        = "cloudlab-dev-igw"
   Environment = "dev"
   ManagedBy   = "terraform"
   Task        = "task-2"   # 驗收時用它過濾：aws ec2 describe-internet-gateways --filters Name=tag:Task,Values=task-2
 }
}


# 可選但建議：讓後續任務（路由表）直接引用，不用再查 ID
output "igw_id" {
 description = "Internet Gateway ID，任務 3 路由表會用到"
 value       = aws_internet_gateway.main.id
}

# ============================================================
# 任務 3：Public Subnet —— 僅建子網，不動路由表
# ============================================================

# 動態查詢目前 region 可用的 AZ，避免硬編碼 AZ 名稱
# （AZ 名稱每個 AWS 帳號映射不同，硬編碼是便攜性壞味道）
data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_subnet" "public_a" {
  vpc_id     = aws_vpc.this.id
  cidr_block = "10.0.1.0/24"   # 從 VPC CIDR 切出；/24 = 256 地址、5 個 AWS 保留

  availability_zone       = data.aws_availability_zones.available.names[0]
  # public 子網的兩個定義條件之一：啟動的 EC2 自動取得公網 IP
  # （另一個條件——IGW 路由——由任務 4 的路由表補上）
  map_public_ip_on_launch = true

  tags = {
    Name        = "cloudlab-dev-subnet-public"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "task-3"
    Tier        = "public"   # 將來用 tag 過濾/審計 public 暴露面
  }
}

# ============================================================
# 任務 4：Public Route Table —— 建表 + 預設路由 + 關聯子網
# ============================================================

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  # 刻意不用 inline route {} block：inline 在增刪條目時會觸發
  # 整張 RT destroy/recreate；獨立 aws_route 只做條目級變更
  tags = {
    Name        = "cloudlab-dev-rt-public"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "task-4"
  }
}

resource "aws_route" "public_internet" {
  route_table_id = aws_route_table.public.id
  # /0 = 預設路由；最長前綴優先保證 10.0.0.0/16 內流量不被攔截
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}

# RT 建好≠生效：關聯到子網才算接管路由
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public_a.id        # 任務 3：subnet-0924ed54981f484b9
  route_table_id = aws_route_table.public.id
}

# ============================================================
# 任務 5：Security Group —— 僅建 SG 與規則，EC2 下半場再掛
# ============================================================
resource "aws_security_group" "public_ec2" {
  name        = "cloudlab-dev-sg-public-ec2"
  description = "Public EC2: SSH from admin only"
  vpc_id      = aws_vpc.this.id   # SG 是 VPC 層資源，跨 VPC 不可引用

  tags = {
    Name        = "cloudlab-dev-sg-public-ec2"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "task-5"
  }
}

# SSH 入向：只信管理端
# 獨立 aws_security_group_rule 資源，理由同 route：
# inline 規則在變更時會觸發整個 SG destroy/recreate
resource "aws_security_group_rule" "ssh_ingress" {
  type              = "ingress"
  security_group_id = aws_security_group.public_ec2.id
  protocol          = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_blocks       = [var.admin_cidr]   # 例如 ["203.0.113.7/32"]
  description       = "SSH from admin workstation"
}

# 出向：dev 階段維持全放行（更新套件、curl 驗證都靠它）。
# 顯式宣告而非依賴預設，是為了讓「放行了什麼」出現在 plan 裡可審計
resource "aws_security_group_rule" "egress_all" {
  type              = "egress"
  security_group_id = aws_security_group.public_ec2.id
  protocol          = "-1"               # -1 = all protocols（ICMP/TCP/UDP 全含）
  from_port         = 0
  to_port           = 0
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow all outbound (dev stage)"
}

output "sg_public_ec2_id" {
  description = "SG ID，EC2 任務掛載時引用"
  value       = aws_security_group.public_ec2.id
}

# ============================================================
# 任務 5 下半場：Key Pair + EC2 —— 納管運算資源
# ============================================================

resource "aws_key_pair" "admin" {
  key_name   = "cloudlab-dev-admin"
  public_key = file(var.admin_public_key_path)   # 只收公鑰；私鑰永不入庫
  tags       = { Name = "cloudlab-dev-admin", Task = "task-5" }
}

# 動態選最新 Amazon Linux 2023，不硬編碼 AMI ID
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]                # 只信官方帳號的映像
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"] # 鎖定 AL2023 正式版命名
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "app" {
  ami           = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  key_name      = aws_key_pair.admin.key_name
  subnet_id     = aws_subnet.public_a.id              # 任務 3
  vpc_security_group_ids = [aws_security_group.public_ec2.id]  # 上半場
  # 子網已設 auto-assign public IP；此處再顯式寫一次，
  # 讓「這台機器有公網 IP」出現在 plan 屬性裡可審計
  associate_public_ip_address = true

  # data source 選出的 AMI 在實例建成後不再有意義：
  # 重建實例只為換 AMI 不是 dev 階段想要的行为，
  # AMI 更新應由明確的管線決策觸發（改變數/篩選條件），而非 plan 的隨機性
  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name        = "cloudlab-dev-ec2-app"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "task-5"
  }
}

output "ec2_app_public_ip" {
  description = "SSH 目標；ssh -i ~/.ssh/cloudlab-dev ec2-user@<此 IP>"
  value       = aws_instance.app.public_ip
}

# ============================================================
# 任務 M1.1：Private Subnet —— 無 IGW 路由，預設封閉
# ============================================================
resource "aws_subnet" "private_a" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = "10.0.2.0/24"   # 地址規劃：Task 1 已預留
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = false           # 與 public 子網相反，顯式寫出可審計 #可以不建Route Table，子網回落到DeFault Route Table，沒有IGW路由，無法上網

  tags = {
    Name        = "cloudlab-dev-subnet-private"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m1-1"
    Tier        = "private"   # 與 public 子網同規則：用 tag 過濾/審計
  }
}

# ============================================================
# 任務 M1.2a：Private Route Table —— 空表，只為承接 gateway endpoint 路由
# ============================================================
# 為什麼不在 default main RT 上掛 endpoint：
# repo 紀律「不動預設 main route table」。建獨立表 = 讓「private 子網的路由」
# 出現在 plan 裡可審計，也為 M2 Fargate 的網路面打好結構。
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  # 刻意不放任何 aws_route：private 子網無出網需求（無 NAT、無 IGW）
  tags = {
    Name        = "cloudlab-dev-rt-private"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m1-2"
  }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private_a.id
  route_table_id = aws_route_table.private.id
}

# ============================================================
# 任務 M1.2b：S3 Gateway Endpoint —— 免費，AWS 官方案例的頭號省錢項
# ============================================================
# Gateway endpoint 只支援 S3/DynamoDB，完全免費（無小時費、無每 GB 費），
# 機制是路由表條目指向 prefix list（pl-xxx），不是 PrivateLink ENI。
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.ap-east-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]

  tags = {
    Name        = "cloudlab-dev-vpce-s3"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m1-2"
  }
}

# ============================================================
# 任務 M1.3a：Endpoint Security Group —— 443 只從 VPC 內部
# ============================================================
resource "aws_security_group" "vpc_endpoints" {
  name        = "cloudlab-dev-sg-vpc-endpoints"
  description = "Interface endpoints: HTTPS from VPC CIDR only"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name        = "cloudlab-dev-sg-vpc-endpoints"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m1-3"
  }
}

resource "aws_security_group_rule" "endpoints_ingress" {
  type              = "ingress"
  security_group_id = aws_security_group.vpc_endpoints.id
  protocol          = "tcp"
  from_port         = 443
  to_port           = 443
  # M1.3 用 cidr_blocks = [var.cidr_block]（整個 VPC 都能打 endpoint）
  # M2.6 收窄為 SG-to-SG：只有 fargate tasks SG 的成員能打 endpoint —— 零信任的「默認拒絕＋顯式放行」落到實處
  source_security_group_id = var.fargate_tasks_sg_id
  description       = "HTTPS from within Fargate tasks SG (VPC internal) only"
}

# ============================================================
# 任務 M1.3b：三個 Interface Endpoints
# ============================================================
# 為什麼是這三個：Fargate 拉映像檔走 ECR api（授權/token）+ ECR dkr（映像層，
# 實際傳輸在 S3，所以 M1.2 的 S3 gateway endpoint 是必要搭配）；
# 容器日誌走 CloudWatch Logs。合起來 = Fargate 在 private subnet 的
# 「無 NAT 最小閉環」。
#
# 成本意識（講得出數字）：
# - Gateway（S3）：完全免費
# - Interface：約 US$0.01/AZ-小時（≈US$7.30/AZ-月）+ 約 US$0.01/GB 處理費
#   → 3 個 × 1 AZ ≈ US$22/月；對 NAT（ap-east-1 ≈US$45/月 + US$0.045/GB）仍便宜，
#     且 interface endpoint 每 GB 處理費比 NAT 便宜約 78%
# - 單 AZ 是成本取捨：AWS 建議 ≥2 AZ（AZ 掛了該 zone 的資源失去服務存取），
#   dev/lab 接受此風險，寫在這裡當決策痕跡

resource "aws_vpc_endpoint" "ecr_api" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.ap-east-1.ecr.api"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private_a.id]
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true   # 必開：讓服務公網 DNS 在 VPC 內解析到 endpoint ENI 的私網 IP

  tags = { Name = "cloudlab-dev-vpce-ecr-api", Task = "m1-3" }
}

resource "aws_vpc_endpoint" "ecr_dkr" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.ap-east-1.ecr.dkr"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private_a.id]
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = { Name = "cloudlab-dev-vpce-ecr-dkr", Task = "m1-3" }
}

resource "aws_vpc_endpoint" "logs" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.ap-east-1.logs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private_a.id]
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = { Name = "cloudlab-dev-vpce-logs", Task = "m1-3" }
}

# ============================================================
# 任務 M2.1：Public Subnet B —— ALB 強制 ≥2 AZ，這是單 AZ 紀律的唯一例外
# ============================================================
resource "aws_subnet" "public_b" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = "10.0.3.0/24"   # 地址規劃：10.0.1 public-a / 10.0.2 private-a / 10.0.3 public-b
  availability_zone       = data.aws_availability_zones.available.names[1]  # ap-east-1b
  map_public_ip_on_launch = false  # 只給 ALB 用、不放運算節點：關閉自動配發公網 IP（Security Hub EC2.15），
                                 # 防未來誤放 EC2/Fargate task 進來時意外暴露

  tags = {
    Name        = "cloudlab-dev-subnet-public-b"
    Environment = "dev"
    ManagedBy   = "terraform"
    Task        = "m2-1"
    Tier        = "public"
  }
}

# 與 public-a 共用「public 路由意圖」的那張 RT（local + 0.0.0.0/0 → IGW）——
# 一張 RT 對應一種意圖；B 的意圖與 A 相同，不為它複製第二張表（重複狀態＝漂移風險）。
# 也不讓它回落 default main RT（repo 紀律：不動預設表，預設封閉——落上去會安靜斷外網）。
resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

# ============================================================
# 任務 M2.6b：S3 Prefix List ID —— 讓 Fargate Tasks SG 能引用 S3 Gateway Endpoint
# ============================================================
data "aws_region" "current" {}   # data source 不跨 module：ecs 那份（M2.4b）是 module.ecs 的私有命名空間，vpc 要自己的
data "aws_prefix_list" "s3" {
  name = "com.amazonaws.${data.aws_region.current.name}.s3"   # 找 region 的 S3 gateway endpoint prefix list id
}