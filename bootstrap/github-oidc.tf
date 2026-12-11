# Account-level shared trust anchor。唔放 thumbprint_list：
# AWS provider 文件說明 GitHub 屬 AWS 以自身 trusted CA library 驗證嘅 IdP，
# 配置 thumbprint 亦唔用於 verification；省略可避免將過期指紋當安全依據。
resource "aws_iam_openid_connect_provider" "github_actions" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  tags = merge(local.common_tags, {
    Name = "github-actions-oidc"
  })
}

output "github_oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.github_actions.arn
}