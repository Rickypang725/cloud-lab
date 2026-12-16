# Cloud Lab — AWS Platform & Identity, Infrastructure as Code

> 從零到有公網的安全 VPC，全程 IaC 紀律：每個任務一筆 commit、
> 每個決策寫明原因、每步驗收有 plan/CLI 證據，並親手驗證全毀重建。
>
> 演進：M1 公網 EC2 → M2b 完整 platform（private subnets、VPC endpoints、ALB、
> ECS Fargate、ECR——companion app repo 嘅運行平台）→ M3 GitHub Actions OIDC 身份層。

## Architecture (M1 起點)

```mermaid
flowchart TD
    Internet --> IGW
    IGW -->|0.0.0.0/0| RT[Route Table public]
    RT -->|association| PS[Public Subnet<br>10.0.1.0/24 · public_a]
    PS --> SG[Security Group<br>ingress tcp/22 ← admin/32]
    SG --> EC2[EC2 t3.micro · AL2023]
```

M2b/M3 之後嘅完整樣貌見下文兩節；mermaid 保留 M1 起點做演進對照。

## Platform Layer (M2b, tag `m2b-complete`)

- **VPC**：public×2 ＋ private×2 subnets；bastion EC2 喺 public，Fargate tasks 喺 private（冇 public IP）。
- **Egress 設計**：interface endpoints（ECR api/dkr、logs）＋ S3 gateway endpoint（managed prefix list）——tasks 唔使 NAT 都可以 pull image＋寫 logs。
- **ALB**：admin /32 SG-to-SG 到 fargate SG；`drop_invalid_header_fields`；4xx/5xx 固定回應唔洩漏架構。
- **ECS cluster ＋ ECR**（`force_delete`：platform destroy 清倉，app destroy 留貨）。
- **零 state coupling**：companion repo `premium-financing-calculator` 用 Terraform data source（name/tag 做錨點，全毀重建 ID 變名唔變）lookup 本平台，兩 repo 各有各嘅 state（S3 後端）。

## GitHub Actions OIDC (M3, tag `m3-complete`)

- `bootstrap/`：**長生錨**——OIDC provider（無 thumbprint_list，2025+ 自動機制）＋ S3 state bucket（`use_lockfile`）；destroy-to-zero 都唔拆。
- `envs/dev/github-actions.tf`：deploy role `cloudlab-dev-github-actions-deploy`。
  - Trust = `aud: sts.amazonaws.com` ＋ **immutable sub**（repo numeric ID + `environment:dev`，post-2026-07 格式）。
  - 12 Sids，read-wide / write-narrow；`iam:PassRole` 帶 `PassedToService: ecs-tasks`。
  - `ecs:DeregisterTaskDefinition` 係 `Resource:"*"`——AWS 唔支援 resource-level（containers-roadmap#929），每個 `*` 都有文件理由。
- **GitHub 側**：`dev` environment（custom branch policy 限 main，要先 PUT 開通 `custom_branch_policies=true` 先掛得落）＋ environment variable `PF_DEV_DEPLOY_ROLE_ARN`。
- **教訓**：GitHub role 權限枚舉要連 app repo `data.tf`——data source 都有 plan refresh 讀路徑（`aws_vpc` 讀 dns 屬性觸發 `DescribeVpcAttribute`，live interception 實錄）。

## Address Plan

| 區段 | CIDR | 狀態 |
|---|---|---|
| VPC | 10.0.0.0/16 | ✅ |
| Public (ap-east-1a/b) | 10.0.1.0/24 · 10.0.2.0/24 | ✅ |
| Private (ap-east-1a/b) | 10.0.3.0/24 · 10.0.4.0/24 | ✅ (M2b) |
| Spare | 10.0.5.0/24+ | Reserved |

## Tech Stack

AWS (VPC / EC2 / ALB / ECS / ECR / IAM / VPC endpoints) · Terraform (S3 backend + lockfile) · Git · GitHub Actions OIDC · Amazon Linux 2023

## Why This Repo Is Different

- **決策有理由**：不動預設 main route table（預設封閉）、SG /32 白名單（零信任）、
  CIDR 先規劃（單向門）——每個 commit message 的 why 欄都寫著原因
- **證據驅動**：每個任務 = plan 對基線 + `aws ec2/ecs/ecr/iam describe-*` 讀回 + 實測（curl/SSH）
- **可重現**：`terraform destroy && terraform apply` 從空帳號回到平台完整運作，全程驗證
- **狀態掌控**：taint/untaint、import 收編 orphan、`state mv` 零中斷 refactor、
  perpetual diff 防禦（lifecycle.ignore_changes）
- **成本歸零**：destroy-to-zero 紀律——冇用就拆，task def revision 鏈 :4→:8 全部有 CD run 編號實證

## Task History (= commit log)

| Task | 內容 |
|---|---|
| 1 | VPC 10.0.0.0/16 |
| 2 | IGW attach（1:1） |
| 3 | Public Subnet |
| 4 | Route Table 接通 IGW |
| 5 | SG 白名單 + Key Pair + EC2 |
| A | 破壞與重建：targeted destroy / 全毀 / 一鍵重建 / state 手術 |
| M2b | Platform layer：private subnets、VPC endpoints、ALB、ECS Fargate、ECR（companion app 嘅運行平台） |
| M3 | GitHub OIDC：provider + state bucket（bootstrap）＋ deploy role（envs/dev）＋ GitHub environment |

## Reproduce

```bash
# 一次性長生錨：OIDC provider + state bucket
terraform -chdir=bootstrap init && terraform -chdir=bootstrap apply

# 平台層：~數分鐘由零到完整 platform（VPC/ALB/ECS/ECR/deploy role）
terraform -chdir=envs/dev init && terraform -chdir=envs/dev apply

# 帳號歸零（bootstrap 保留）
terraform -chdir=envs/dev destroy
```

Companion repo `premium-financing-calculator` 負責 app layer（TG / listener rule / task definition / ECS service），由 GitHub Actions（OIDC）部署。

## Roadmap

NAT Gateway（現時 tasks egress 行 endpoints 已足夠）→ Multi-AZ Fargate → 觀測（alarms / dashboard）
