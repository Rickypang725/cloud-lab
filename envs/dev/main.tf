terraform {
  required_version = ">= 1.11"

  backend "s3" {
    bucket       = "tf-state-433269483086"
    key          = "envs/dev/vpc.tfstate"  # 依模組分路徑，與 bootstrap state 隔離
    region       = "ap-east-1"
    use_lockfile = true                    # Phase 1 建置的鎖定機制
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "ap-east-1"
  # 刻意不內嵌 profile：身分由 AWS_PROFILE 環境變數注入，code 與身分解耦
}

module "vpc" {
  source     = "../../modules/vpc"
  cidr_block = "10.0.0.0/16"
  vpc_name   = "cloudlab-dev-vpc"
  tags = {
    Environment = "dev"
    ManagedBy   = "terraform"
  }
  admin_cidr = var.admin_cidr   # 把 root 收到的值遞進子模組
  admin_public_key_path = var.admin_public_key_path   # 把 root 收到的值遞進子模組
  fargate_tasks_sg_id = module.ecs.fargate_tasks_sg_id
}

module "ecs" {
  source = "../../modules/ecs"

  ecr_repository_arn   = module.ecr.repository_arn
  vpc_id_sg            = module.vpc.vpc_id
  # M2.6 —— vpc_endpoints_sg_id / s3_prefix_list_id（vpc module 那時才有這兩個 output）
  # 只傳跨模組依賴（root 變數）；log group 在同一模組內，policy 直接引用，不傳變數
  vpc_endpoints_sg_id  = module.vpc.vpc_endpoints_sg_id
  s3_prefix_list_id    = module.vpc.s3_prefix_list_id
}

module "ecr" {
  source = "../../modules/ecr"
}

module "alb" {
  source = "../../modules/alb"

  vpc_id             = module.vpc.vpc_id
  public_subnet_a_id = module.vpc.public_subnet_a_id
  public_subnet_b_id = module.vpc.public_subnet_b_id
  admin_cidr         = var.admin_cidr
  fargate_tasks_sg_id = module.ecs.fargate_tasks_sg_id
}

output "ec2_app_public_ip" {
  description = "SSH 目標；ssh -i ~/.ssh/cloudlab-dev ec2-user@<此 IP>"
  value       = module.vpc.ec2_app_public_ip   # 把子模組的輸出轉出口到 root
}
