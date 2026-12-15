data "aws_caller_identity" "current" {}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  m3_account_id = data.aws_caller_identity.current.account_id
  m3_state_key  = "premium-financing-calculator/envs/dev/terraform.tfstate"
  m3_github_sub = "repo:Rickypang725@115534120/premium-financing-calculator@1461008947:environment:dev"
}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.m3_github_sub]
    }
  }
}

resource "aws_iam_role" "github_actions_deploy" {
  name                 = "cloudlab-dev-github-actions-deploy"
  description          = "GitHub Actions deployment role for premium-financing-calculator dev"
  assume_role_policy   = data.aws_iam_policy_document.github_actions_trust.json
  max_session_duration = 3600

  tags = {
    Name      = "cloudlab-dev-github-actions-deploy"
    Project   = "premium-financing-calculator"
    ManagedBy = "terraform"
    Task      = "m3-2"
  }
}

data "aws_iam_policy_document" "github_actions_deploy" {
  # Remote state：ListBucket 只見本 app prefix；state/lock object 分開授權。
  statement {
    sid       = "M3StateList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::tf-state-${local.m3_account_id}"]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        "premium-financing-calculator/envs/dev",
        "premium-financing-calculator/envs/dev/*"
      ]
    }
  }

  statement {
    sid    = "M3StateObject"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = [
      "arn:aws:s3:::tf-state-${local.m3_account_id}/${local.m3_state_key}"
    ]
  }

  statement {
    sid    = "M3StateLock"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject"
    ]
    resources = [
      "arn:aws:s3:::tf-state-${local.m3_account_id}/${local.m3_state_key}.tflock"
    ]
  }

  # Read-wide：所有跨 repo data sources、plan refresh、部署後 ECS/TG 驗收。
  statement {
    sid    = "M3Read"
    effect = "Allow"
    actions = [
      "ec2:DescribeVpcs",
      "ec2:DescribeVpcAttribute",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ecr:DescribeRepositories",
      "ecr:DescribeImages",
      "ecr:ListImages",
      "ecr:ListTagsForResource",
      "ecs:DescribeClusters",
      "ecs:DescribeServices",
      "ecs:DescribeTaskDefinition",
      "ecs:DescribeTasks",
      "ecs:ListServices",
      "ecs:ListTasks",
      "ecs:ListTaskDefinitions",
      "ecs:ListTagsForResource",
      "elasticloadbalancing:DescribeLoadBalancers",
      "elasticloadbalancing:DescribeLoadBalancerAttributes",
      "elasticloadbalancing:DescribeListeners",
      "elasticloadbalancing:DescribeListenerAttributes",
      "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTargetGroupAttributes",
      "elasticloadbalancing:DescribeTargetHealth",
      "elasticloadbalancing:DescribeRules",
      "elasticloadbalancing:DescribeTags",
      "iam:GetRole",
      "logs:DescribeLogGroups",
      "logs:ListTagsForResource",
      "logs:DescribeLogStreams",
      "logs:GetLogEvents",
      "logs:FilterLogEvents",
      "sts:GetCallerIdentity"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "M3EcrAuth"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "M3EcrPushScoped"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart"
    ]
    resources = [
      "arn:aws:ecr:ap-east-1:${local.m3_account_id}:repository/cloudlab-dev-*"
    ]
  }

  statement {
    sid       = "M3PassExecutionRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.m3_account_id}:role/cloudlab-dev-ecs-execution"]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  # revision ARN 喺註冊前未存在，AWS 唔支援喺呢度按未來 revision 收窄。
  statement {
    sid       = "M3EcsTaskDefRegister"
    effect    = "Allow"
    actions   = ["ecs:RegisterTaskDefinition"]
    resources = ["*"]
  }

  statement {
    sid       = "M3EcsTaskDefDeregister"
    effect    = "Allow"
    actions   = ["ecs:DeregisterTaskDefinition"]
    resources = ["*"]
  }

  statement {
    sid    = "M3EcsTaskDefScoped"
    effect = "Allow"
    actions = [
      "ecs:TagResource",
      "ecs:UntagResource"
    ]
    resources = [
      "arn:aws:ecs:ap-east-1:${local.m3_account_id}:task-definition/pf-dev-*",
      "arn:aws:ecs:ap-east-1:${local.m3_account_id}:task-definition/pf-dev-*:*"
    ]
  }

  statement {
    sid    = "M3EcsServiceScoped"
    effect = "Allow"
    actions = [
      "ecs:CreateService",
      "ecs:DeleteService",
      "ecs:UpdateService",
      "ecs:TagResource",
      "ecs:UntagResource"
    ]
    resources = [
      "arn:aws:ecs:ap-east-1:${local.m3_account_id}:service/cloudlab-dev/pf-dev-*",
      "arn:aws:ecs:ap-east-1:${local.m3_account_id}:cluster/cloudlab-dev"
    ]
  }

  statement {
    sid    = "M3ElbScoped"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:CreateTargetGroup",
      "elasticloadbalancing:DeleteTargetGroup",
      "elasticloadbalancing:ModifyTargetGroup",
      "elasticloadbalancing:ModifyTargetGroupAttributes",
      "elasticloadbalancing:CreateRule",
      "elasticloadbalancing:DeleteRule",
      "elasticloadbalancing:ModifyRule",
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags"
    ]
    resources = [
      "arn:aws:elasticloadbalancing:ap-east-1:${local.m3_account_id}:targetgroup/pf-dev-*/*",
      "arn:aws:elasticloadbalancing:ap-east-1:${local.m3_account_id}:listener-rule/app/cloudlab-dev-*/*/*",
      "arn:aws:elasticloadbalancing:ap-east-1:${local.m3_account_id}:listener/app/cloudlab-dev-*/*"
    ]
  }
}

resource "aws_iam_role_policy" "github_actions_deploy" {
  name   = "pf-dev-github-actions-deploy"
  role   = aws_iam_role.github_actions_deploy.id
  policy = data.aws_iam_policy_document.github_actions_deploy.json
}

output "github_actions_deploy_role_arn" {
  value = aws_iam_role.github_actions_deploy.arn
}