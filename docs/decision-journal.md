# Decision Journal

每當發現自己停在一個抉擇超過約 20 分鐘，就記一筆（5 分鐘內寫完）。

## 2026-11-20 — M1.2½ IAM 最小化的四堂課
- 抉擇：apply 被 ec2:CreateVpcEndpoint 拒絕後如何處理
- 選了：不去 console 亂加權限湊合，走「repo JSON 為 SSOT」流程：對帳 live policy → 發現 Task5 drift（當初 console 加過沒回寫 repo）→ 抄回消 drift → 補 Task5＋M1 statements → 同步 live → 新 SSO session → dry-run 驗證 → apply
- 連鎖教訓：(1) 讀寬寫窄——ec2:Describe* 放寬（唯讀無害、需求集合由 provider 決定不可預測），寫操作維持逐 task 精確；(2) IAM action 單複數無規律——DeleteVpcEndpoints/DescribeVpcEndpoints 複數、Create/Modify 單數，被拒時逐字讀錯誤訊息裡的 action 名；(3) tainted resource——create 後讀取失敗會標記 tainted，下次 apply 先毀後建，「看到 destroy 了沒叫 destroy 的東西」第一假設就是它
- （least privilege 實戰、drift 處理、SSO session 語義、dry-run 驗證）

## 2026-11-20 — 動態 admin IP vs /32 白名單
- 抉擇：家寬 IP 在 .34/.37 之間間變動，遲早把自己鎖在 SG 外
- 選了：現階段維持 variable＋手動改；更優解法譜系記下（Session Manager 不開 22 埠、或放寬到 /24）

## 2026-11-20 — NAT 緩議（FinOps 數字修正版）
- 選了：VPC Endpoints 先於 NAT。S3 gateway endpoint 完全免費；ECR×2＋Logs 三個 interface endpoints 約 US$0.01/AZ-小時（≈US$7.30/AZ-月）＋約 US$0.01/GB → 單 AZ ≈US$22/月；NAT ap-east-1 ≈US$45/月＋US$0.045/GB，interface endpoint 每 GB 處理費便宜約 78%
- 修正：早前「endpoints 免費」的說法不精確——interface 型是計費的；單 AZ 是 dev 的成本取捨（AWS 建議 ≥2 AZ）
- （break-even 思維、per-AZ 計費乘數）

## 2026-11-20 — M1.0 基線從零建立
- 抉擇：plan 顯示 11 資源全建 → 判斷 state 空（Task A 後帳號歸零，destroy 清空 state）
- 選了：state 空＋雲端空的對帳證據齊 → apply 建基線 → SSH 驗證三合一（SSH＋出網＋SG /32）
- （state 與雲端一致性判斷）

## 2026-11-24 — M1.3 完成＋DNS 排查方法論

### M1.3/M1.4 完成
ECR×2＋Logs interface endpoints 建成並驗收（三個 hostname 私網解析＋ENI IP 一一對應）；destroy→apply 全毀重建約 2 分鐘還原。tag m1-complete。★★★

### DNS 排查四連（教訓密度最高的一天）
1. service identifier ≠ hostname：`ecr.api.&lt;region&gt;` 是 service_name 識別符，公網不存在（NXDOMAIN）；client 真正解析 `api.ecr.&lt;region&gt;`。拿錯名字測試白排查一輪。驗收要用 client 視角。★★★
2. NXDOMAIN with 公網 SOA ≠ private DNS 壞：只證明「該名字的 zone 不存在」，該名字可能本來就不存在。必須對照公網解析結果判讀。
3. bare alias `ecr.&lt;region&gt;` 回落公網屬預期：managed PHZ 只蓋 `dkr.ecr.&lt;region&gt;` 命名空間；現代 ECS 用 api.ecr + &lt;acct&gt;.dkr.ecr，不影響 M2。
4. 對照實驗隔離變因：解析失敗時，先測一個無關名字（s3.ap-east-1）確認 resolver 鏈健康，再往下查——一次只動一個變數。★★

### git branch -d 雙檢查
-d 要求 merged to HEAD **和** upstream 兩者；upstream 檢查失敗 ≠ 工作丟失（讀 warning 的 "merged to HEAD"）。本次實質無損，但流程教訓：merge 前先確認 feature branch 已 push。證據分兩層：遠端分支視圖 vs main 上的 merge commit。★★

## 2026-11-26 — M2.4 批次（IAM 觸達面三連炸＋命名規則 v2 翻案＋審計方法論）

**#2026-11-26a 命名規則 v2：tag Name 與 API name 刻意分離，兩層各管一件事**

- Choice：tag Name 統一 `cloudlab-dev-<component>`（人讀＋協作共同詞彙）；API name 跟服務慣例＋IAM 前綴匹配目標（安全契約）；terraform 地址維持邏輯層——三層分離不追求統一
- 過程：AI 先拍板 B（tag＝API name 合一）；Ricky 以「tag 是給開發者看的，合一後管理兩個難點（sidecar `svc-cloudlab-*` 規則例外、`ecs-fargate-*` 跨層認知負擔）」挑戰後客觀重評，翻回 A；因 fix-names apply 未跑，雲端零變更，慣例級決策在 apply 前拍死
- Cost：一次來回辯論；之後每個新慣例必附 legacy 審計
- ★★★★★ 命名習慣的統一性決策：「身份層 vs 可讀層 vs 邏輯層」的三層模型

**#2026-11-26b IAM role 的完整觸達面：不是一條 CreateRole 的事**

- Choice：權限設計從「create 動詞」升級為「觸達面清單」——建 1（CreateRole）＋讀回 4（GetRole、ListRolePolicies、ListAttachedRolePolicies、ListRoleTags）＋刪前偵查（ListInstanceProfilesForRole）
- 觸發：M2.4 apply 三連炸——create 後讀回炸 ListAttachedRolePolicies、SG description 全形破折號非 ASCII、刪前偵查炸 ListInstanceProfilesForRole；三條都進了標準循環
- 通則：partial apply 恢復路徑＝「tracked 不手動刪 → tainted → replace」，首次實戰驗證

**#2026-11-26c ASCII-only 欄位：SG／IAM description 拒收全形字元**

- 事實：全形破折號 — 直接炸 InvalidParameterValue
- 通則：所有 description 欄位視為 ASCII-only；輸入法殘骸是 AI 產物的典型髒點，生成時過濾非 ASCII 是交付前檢查項
- ★★ 小坑但高頻，防線：grep description 欄位的非 ASCII

**#2026-11-26d describe 預設欄位子集：None ≠ 資源沒有該屬性**

- 事實：`describe-clusters` 需 `--include SETTINGS` 才返回 settings；看到 containerInsights=None 誤判 config 沒生效，實際 plan No changes 才是 config 與 state 一致的證據
- 通則：交叉驗證用 plan，不用 describe 的欄位缺失下結論；預設欄位子集是 AWS CLI 的普遍行為
- ★★★ 驗收命令設計的可靠性原則

**#2026-11-26e 錯誤分類防線：不保證零失誤，保證每類失誤有防線**

- Choice：面對「你如何保證不再失誤」的質疑，回答改為系統性框架——模式類失誤→skill 清單（當天回寫）、邏輯類失誤→plan tripwire（執行前攔截）、事實類失誤→實測驗收（執行後證據）
- 當天演示：用 grep 對任務書執行 skill 清單，證明清單不是裝飾
- ★★★★ 這是整個 AI 協作方法論的錨點條目

**#2026-11-26f 修一漏一：ALB SG 漏補 egress=[]，plan 攔下**

- 事實：安全審查修正只修 fargate SG 的預設出站，漏了同批 ALB SG——「只修被點名的那個」是重複失敗模式
- 通則：修一類問題時 grep 全部同類資源；plan 裡 `egress = (known after apply)` 是預設存活的 tell
- ★★★ 與 11-28 的 inline/rule 混用條目互為姊妹篇

## 2026-11-28 — M2.5 批次（ALB 落地：四次 apply 的收斂全記錄）

**#2026-11-28a SG 規則管理風格：inline vs rule 資源，一個 SG 只能選一種**

- Choice：ALB SG 全部規則轉 inline blocks，棄用 `aws_security_group_rule` 資源
- Options：①混用（官方文件明載禁忌，實測 plan 無限翻轉）②維持 rule 資源＋放棄 `egress=[]`（預設 allow-all 出站存活，安全審查不過）③全 inline ✓
- Rationale：「預設拒絕＋顯式放行」要同屏可審；inline 才能消滅 AWS 隱藏預設
- Cost：一次 state 收斂（naive path 兩段式 apply）；M1 的 vpc_endpoints/public_ec2 SG 仍舊風格 → M3 hygiene 候選
- ★★★★★ 必須ReCap：文件禁忌、plan tripwire 攔截、`state rm` 收養 vs naive 收斂的取捨

**#2026-11-28b flagged ≠ landed：點名過的權限必須 grep 驗證落地**

- Choice：交付前 grep permission-set JSON，驗證每個被審查點名的 action 真的在裡面
- 觸發：`ModifyLoadBalancerAttributes` 在分析時被點名「要補」，更新 JSON 時只補了 `GetSecurityGroupsForVpc` 就掉落 → apply 403、LB tainted
- 附加通則：config 裡每個非預設 attribute＝create 後一次 Modify/Set 呼叫，權限要同時蓋住兩者
- ★★★★ 講「如何防止 AI 協作中的注意力掉落」的具體機制

**#2026-11-28c module output 不等於 root output**

- Choice：M2.5 補 `envs/dev/outputs.tf` root 轉出口（M2.7 的 pf_* 系列也放這裡）
- 學到的模型：output 三層可見性——資源屬性 → module outputs（引用鏈內）→ root outputs（CLI／remote state 唯一入口）；新 output 要 apply 一次才進 state，即使 No changes
- ★★★ 基礎但正是「安靜失敗」類（錯誤訊息的提示幫不上忙）

**#2026-11-28d 動態 IP 第二例：SG deny 的真實表現是 RST，不是教科書的 timeout**

- 事實：白名單 119.247.110.56 → 219.76.24.42 漂移；SG deny 理論上 drop→timeout (28)，實測收到 RST (56)——路徑中介（ISP middlebox）對被丟棄的流注入 RST
- 附帶觀察：SSH（22）一直通而 HTTP（80）被擋，曾構成「企業代理攔截」的假設——最後證明是 IP 漂移，但假設樹本身值得保留
- M3 候選：`data "http"` 自動取 ifconfig.me（取捨：plan 依賴外網＋IP 漂移造成常駐 diff）
- ★★★★ 診斷方法論素材：錯誤碼（56 vs 28）本身是證據

**#2026-11-28e partial apply 恢復方法論第二次驗證**

- 事實：M2.4 role、M2.5 LB 兩次 partial apply，都走「tracked 不手動刪 → tainted → replace」健康收斂；本次 LB replace 附帶新 DNS（用 `terraform output` 取值，不記字面值）
- 對照邊界：untracked 孤兒才允許 CLI 刪——兩條規則各有實例
- ★★★★ ReCap 恢復Partial Apply後的印象

## 2026-11-30 — M2.6 批次（雙向收緊：endpoint SG-to-SG＋fargate 出站顯式化）

**#2026-11-30a destroy 路徑的 Delete 對應：子資源有自己的刪除動詞**

- 觸發：M2 首次全毀炸 `ecr:DeleteLifecyclePolicy` 403——`PutLifecyclePolicy` 有配、Delete 沒配
- 通則：權限設計時每個 Put/Create 都配 destroy 路徑的 Delete 對應；「主資源 Delete 已備齊」不涵蓋子資源（lifecycle policy、retention 等各有獨立動詞）
- Cost：一輪標準循環（補 action→sync→新 session→重跑）；destroy 冪等所以無殘骸
- ★★★★ 權限完整性檢查的具體角度：pairs, not singles

**#2026-11-30b 指令可見度不對稱：會影響 plan 的指示不准只放括號**

- 觸發：同日兩次——`fargate_tasks_sg_id` 的 variables 宣告、`data.aws_region.current` 補宣告，都藏在任務書括號裡，執行時才炸（Reference to undeclared resource）
- Choice：任務書慣例落地：wiring 類指令一律給正式代碼塊，括號只放補充說明
- 脈絡：與 M2.2 掛線事故同源；兩次都是執行者（人類）抓出，不是 AI 自審
- ★★★★ 「人類審查 AI 產出」價值的實證：AI 系統性低估自己括號裡的指令

**#2026-11-30c data source 不跨 module：命名空間隔離不是重複**

- 事實：`module.ecs.aws_prefix_list` 引用 的 `data.aws_region.current` 對 `module.vpc` 不可見（完整地址是 `module.ecs.data.aws_region.current`）；vpc 要用得自己宣告一份
- 理由：隔離＝module 可搬遷性；依賴「隔壁 module 剛好有」是隱性耦合，搬走即壞
- ★★★ 基礎認知，但正是「為什麼不 DRY 掉它」的面試考點

**#2026-11-30d SG 儲存模型：同 port 規則合併存放，驗收預期要按 storage model 寫**

- 事實：兩個 inline egress block（同 tcp/443）在 AWS 側存為一個 IpPermission，UserIdGroupPairs 與 PrefixListIds 並列、各自 description 保留；table 輸出只有一行
- 教訓：AI 預期「兩條規則＝兩行」是按授權呼叫想像儲存模型，被實測修正；驗收 SG 規則用 `--output json` 看 source 列表，不數 table 行數
- ★★★★ 承認並當場修正 AI 錯誤預期的實例；describe 輸出解讀的深度體現

**#2026-11-30e 跨 repo 契約顯式化：pf_ outputs 是機器可讀接口清單*
Choice：平台提供給 Repo 2 M2b 的一切（ECR repo URL、cluster ARN、execution role、ALB DNS、listener ARN、SG id、private subnet）用 7 個 pf_* root outputs 寫死，Repo 2 用 data source by tag 現查
附帶判定：ec2_app_public_ip／alb_dns_name 不移除——pf_ 前綴＝Repo 2 契約層，非 pf_＝平台運維層，職責已分，移除反而增加日常查詢成本
★★★★ 「跨 repo 的接口設計思維」：契約不是文件，是 terraform 裡的 output

#2026-11-30f 可重現性第二次驗證：全毀重建帶著 M2 全套資源
事實：M1.4 首演後，M2.7 帶著 9 個 M2 新資源再跑一次——state 數對上銷毀前基準、4 endpoints／ALB active／cluster ACTIVE／curl 503 四連綠
脈絡：與 11-28e 的「partial apply 恢復」互補——一個證明「壞了能恢復」，一個證明「毀了能重建」，IaC 的兩個可信度支柱各有一次完整證據
★★★★★