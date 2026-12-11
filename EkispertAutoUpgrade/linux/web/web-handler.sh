#!/usr/bin/env bash
set -u

KIT_DIR="${EKISPERT_KIT_DIR:-/opt/ekispert-auto-upgrade}"
source "$(dirname -- "$0")/eeed-port.sh" || exit 1
EEED_PORT=$(read_eeed_port "${EKISPERT_ETC_DIR:-/etc}/eeed.conf") || EEED_PORT=''
INBOX_DIR="$KIT_DIR/inbox"
ARCHIVE_DIR="$KIT_DIR/archive"
LOG_DIR="$KIT_DIR/logs"
HISTORY_DIR="$KIT_DIR/history"
HELP_DIR="$KIT_DIR/docs"
LOG_FILE="$LOG_DIR/$(date +%Y-%m).log"
REQUEST_METHOD=''
REQUEST_TARGET=''
CONTENT_LENGTH='0'
AUTO_INSTALL='0'
FORCE_UPLOAD='0'
WEB_AUTO_INSTALL_VISIBLE='no'
WEB_UPLOAD_VISIBLE='no'
DETAIL_INLINE_LIMIT=131072

if grep -qx 'WEB_AUTO_INSTALL_VISIBLE=yes' "$KIT_DIR/web/settings.conf" 2>/dev/null; then WEB_AUTO_INSTALL_VISIBLE='yes'; fi
if grep -qx 'WEB_UPLOAD_VISIBLE=yes' "$KIT_DIR/web/settings.conf" 2>/dev/null; then WEB_UPLOAD_VISIBLE='yes'; fi

mkdir -p "$INBOX_DIR" "$ARCHIVE_DIR" "$LOG_DIR" "$HISTORY_DIR"
log() { printf '%s [%s] [Web] %s\n' "$(date '+%F %T')" "$1" "$2" >> "$LOG_FILE"; }
send_header() { printf 'HTTP/1.1 %s\r\nContent-Type: %s\r\nConnection: close\r\n\r\n' "$1" "$2"; }
send_json() { send_header "$1" 'application/json; charset=utf-8'; printf '%s' "$2"; }
json_escape_value() { printf '%s' "$1" | sed ':a;N;$!ba;s/\\/\\\\/g;s/"/\\"/g;s/\r//g;s/\n/\\n/g'; }

render_page() {
  local auto_class='auto-install-hidden'
  local upload_class='' upload_initial='false'
  [ "$WEB_AUTO_INSTALL_VISIBLE" != 'yes' ] || auto_class='auto-install-visible'
  if [ "$WEB_UPLOAD_VISIBLE" = 'yes' ]; then upload_class=' upload-area-visible'; upload_initial='true'; fi
  cat <<'HTML' | sed -e "s/__AUTO_INSTALL_CLASS__/$auto_class/" -e "s/__UPLOAD_AREA_CLASS__/$upload_class/" -e "s/__UPLOAD_INITIAL__/$upload_initial/"
<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>駅すぱあと アップグレード管理</title>
<style>
:root{--brand:#ff5a1f;--brand-dark:#e8460b;--brand-soft:#fff1e8;--ink:#242424;--muted:#6f7378;--line:#e7e3df;--page:#f7f8fa;--success:#18855b;--danger:#b52d3c;--warning:#a76a12}*{box-sizing:border-box}html{background:var(--page)}body{min-height:100vh;margin:0;color:var(--ink);font-family:Lato,"Noto Sans JP","Yu Gothic",Meiryo,sans-serif;background:radial-gradient(ellipse 48% 24% at 8% 3%,#fff0e8 0,transparent 72%),radial-gradient(ellipse 42% 28% at 94% 15%,#fff6e8 0,transparent 72%),var(--page)}body:before{content:"";position:fixed;inset:0;pointer-events:none;z-index:-1;background:linear-gradient(118deg,transparent 0 58%,rgba(255,255,255,.72) 58% 72%,transparent 72%)}.site-header{width:min(1500px,calc(100% - 32px));margin:16px auto 0;padding:18px 32px;display:flex;align-items:center;justify-content:space-between;background:rgba(255,255,255,.96);border:1px solid rgba(255,255,255,.8);border-radius:16px;box-shadow:0 8px 28px rgba(66,52,45,.09)}.brand{display:flex;align-items:center;gap:28px;min-width:0}.brand img{width:154px;height:auto}.brand-meta{display:flex;align-items:center;gap:10px;min-width:0}.brand-title{padding-left:27px;border-left:1px solid #e7dfda;font-size:15px;font-weight:700;letter-spacing:.04em;white-space:nowrap}.version{color:#9a8174;font-size:11px;font-weight:700;white-space:nowrap}.wrap{width:min(1120px,calc(100% - 40px));margin:28px auto 56px}.hero{position:relative;min-height:292px;padding:45px 48px;display:grid;grid-template-columns:minmax(0,1fr) 270px;align-items:center;gap:34px;overflow:hidden;background:#fff;border:1px solid rgba(239,227,219,.9);border-radius:24px;box-shadow:0 12px 38px rgba(90,67,56,.08)}.hero:before{content:"";position:absolute;width:520px;height:340px;right:-155px;top:-120px;border-radius:50%;background:linear-gradient(135deg,#fff5ee,#ffe8dc);transform:rotate(-10deg)}.hero:after{content:"";position:absolute;width:170px;height:170px;right:205px;bottom:-115px;border:34px solid rgba(255,90,31,.07);border-radius:50%}.hero-copy,.hero-panel{position:relative;z-index:1}.eyebrow,.section-kicker{margin:0 0 13px;color:var(--brand);font-size:12px;font-weight:800;letter-spacing:.13em}.hero h1{max-width:680px;margin:0;font-size:clamp(30px,4.2vw,48px);line-height:1.35;letter-spacing:-.025em}.hero h1 em{color:var(--brand);font-style:normal}.lead{max-width:680px;margin:19px 0 25px;color:var(--muted);font-size:15px;line-height:1.9}.steps{display:flex;align-items:center;gap:9px;flex-wrap:wrap}.steps span{display:inline-flex;align-items:center;gap:8px;padding:8px 13px;background:#fffaf7;border:1px solid #f5e3d8;border-radius:999px;color:#5c514c;font-size:12px;font-weight:700}.steps b{display:grid;place-items:center;width:22px;height:22px;border-radius:50%;background:var(--brand);color:#fff;font-size:11px}.hero-panel{min-height:184px;padding:29px 23px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;color:#fff;background:linear-gradient(145deg,#ff713d,#ff4f17);border-radius:24px;box-shadow:0 16px 30px rgba(255,90,31,.24)}.hero-icon{display:grid;place-items:center;width:56px;height:56px;margin-bottom:16px;border:1px solid rgba(255,255,255,.55);border-radius:50%;background:rgba(255,255,255,.16);font-size:27px;font-weight:800}.hero-panel strong{font-size:18px}.hero-panel small{margin-top:9px;line-height:1.6;opacity:.9}.overview{margin-top:22px;display:grid;grid-template-columns:1fr 1.45fr 1fr;gap:14px}.overview-item{min-width:0;padding:19px 23px 21px;border:1px solid var(--line);border-top-width:3px;border-radius:16px;box-shadow:0 8px 24px rgba(64,58,54,.05)}.overview-system{background:#f6fbf8;border-color:#dcebe4;border-top-color:#76b99c}.overview-package{background:#f7faff;border-color:#dfe7f0;border-top-color:#7da2c7}.overview-updated{background:#fffaf4;border-color:#eee2d4;border-top-color:#d7a66a}.overview-label{display:block;margin-bottom:10px;color:var(--muted);font-size:12px;font-weight:700}.overview-value{display:block;overflow-wrap:anywhere;font-size:16px;font-weight:800;line-height:1.55}.system-badge,.result-badge{display:inline-flex;align-items:center;gap:8px;width:max-content;max-width:100%;padding:6px 11px;border-radius:999px;font-size:12px;font-weight:800;white-space:nowrap}.system-badge:before{content:"";width:8px;height:8px;border-radius:50%;background:currentColor}.system-badge.normal,.result-badge.success{color:var(--success);background:#edf8f3}.system-badge.running,.result-badge.running{color:var(--warning);background:#fff7e8}.system-badge.error,.result-badge.failure{color:var(--danger);background:#fff0f2}.card{margin-top:22px;padding:32px 34px;background:rgba(255,255,255,.97);border:1px solid var(--line);border-radius:20px;box-shadow:0 10px 28px rgba(64,58,54,.06)}.card-head{display:flex;align-items:end;justify-content:space-between;gap:20px;margin-bottom:24px}.card h2{margin:0;font-size:23px;letter-spacing:.01em}.card-head p{max-width:470px;margin:0;color:var(--muted);font-size:13px;line-height:1.7}.upload-card{display:none;padding:40px 42px;border-color:#f0d7c9;box-shadow:0 14px 34px rgba(90,67,56,.09)}.upload-area-visible .upload-card{display:block}.upload-zone{min-height:178px;padding:26px 28px;display:flex;flex-direction:column;align-items:stretch;gap:18px;background:linear-gradient(135deg,#fffaf7,#fff);border:2px dashed #efc8b5;border-radius:16px}.upload-label{display:flex;flex-direction:column;gap:7px}.upload-label strong{font-size:18px}.upload-label small{color:var(--muted);line-height:1.6;white-space:nowrap}.upload-zone input[type=file]{width:100%;min-height:70px;padding:14px;background:#fff;border:1px solid #e2d8d2;border-radius:10px;color:#585858;font-size:14px}.upload-zone input[type=file]::file-selector-button{margin-right:12px;padding:14px 19px;border:0;border-radius:8px;background:#eeeae7;color:#403a37;font-weight:700;cursor:pointer}.upload-actions{margin-top:18px;display:flex;align-items:center;justify-content:flex-end;gap:14px}.upload-actions button{min-width:210px}.auto-option{display:flex;align-items:center;gap:8px;padding:11px 13px;border-radius:10px;background:#fff9f5;color:#5c514c;font-size:13px;white-space:nowrap}.auto-option input{width:17px;height:17px;margin:0;accent-color:var(--brand)}.schedule-note{margin:0 auto 0 auto;padding:11px 14px;color:#725d52;background:#fff7f1;border-radius:10px;font-size:13px}.auto-install-visible .schedule-note,.auto-install-visible .auto-mode-hidden{display:none}.auto-install-hidden .auto-option,.auto-install-hidden .auto-mode-visible{display:none}button{padding:13px 22px;border:0;border-radius:10px;background:var(--brand);color:#fff;font-weight:800;letter-spacing:.02em;cursor:pointer;box-shadow:0 7px 16px rgba(255,90,31,.2);transition:.18s ease}button:hover{background:var(--brand-dark);transform:translateY(-1px)}button:disabled{background:#bcb7b3;box-shadow:none;transform:none}#status{min-height:24px;margin-top:14px;font-size:13px;font-weight:700}.error{color:var(--danger)}.ok{color:var(--success)}.history-card{padding-bottom:18px}.history-table-wrap{overflow-x:auto;border:1px solid #eadfd8;border-radius:14px}.history-table{width:100%;border-collapse:collapse;table-layout:fixed}.history-table th,.history-table td{padding:16px 18px;border-bottom:1px solid #eee7e2;text-align:left;vertical-align:top}.history-table th{background:#fff9f5;color:var(--muted);font-size:12px;font-weight:800}.history-table td{color:#48413d;font-size:13px;line-height:1.65}.history-table tbody tr:last-child td{border-bottom:0}.history-table tbody tr:hover{background:#fffdfb}.history-time{width:19%}.history-result{width:13%}.history-package{width:38%}.history-message{width:30%}.package-name{overflow-wrap:anywhere;font-family:Consolas,"Yu Gothic",monospace;color:#7b4c38}.failure-message{color:var(--danger);font-weight:700}.empty-history{padding:42px 20px!important;text-align:center!important;color:var(--muted)!important}.footer{margin-top:22px;text-align:center;color:#97918d;font-size:11px;letter-spacing:.04em}@media(max-width:900px){.hero{grid-template-columns:1fr}.hero-panel{min-height:auto;flex-direction:row;gap:15px;text-align:left}.hero-icon{flex:0 0 auto;margin:0}.overview{grid-template-columns:1fr}.card-head{display:block}.card-head p{margin-top:10px}}@media(max-width:700px){.upload-card{padding:28px 20px}.upload-zone{min-height:0;padding:20px}.upload-label small{white-space:normal}.upload-actions{align-items:stretch;flex-direction:column}.upload-actions button{width:100%}.schedule-note{width:100%}.history-card{padding:25px 20px}.history-table{min-width:760px}}@media(max-width:600px){.site-header{padding:15px 18px}.brand{gap:14px}.brand img{width:106px}.brand-meta{gap:6px}.brand-title{max-width:102px;padding-left:12px;font-size:11px;white-space:normal}.version{font-size:10px}.wrap{width:min(100% - 24px,1120px);margin-top:16px}.hero{padding:30px 23px;border-radius:18px}.hero h1{font-size:30px}.steps{display:grid}.hero-panel{padding:20px}.card{border-radius:16px}.card h2{font-size:20px}}
</style>
<style>
.schedule-note{margin:0 auto 0 0}.health-test{margin-top:12px;padding:7px 11px;border:1px solid #b9d9ca;background:#fff;color:#176b4c;box-shadow:none;font-size:12px}.health-test:hover{background:#edf8f3}.health-test-result{min-height:18px;margin:7px 0 0;color:var(--muted);font-size:11px;line-height:1.5}.health-test-result.ok{color:var(--success)}.health-test-result.error{color:var(--danger)}.detail-button{margin-top:9px;padding:7px 11px;border:1px solid #e7c8b8;background:#fff7f2;color:#a9431d;box-shadow:none;font-size:12px}.detail-button:hover{background:#ffefe6}.detail-dialog{width:min(880px,calc(100% - 32px));max-height:84vh;padding:0;border:1px solid #e3d8d1;border-radius:8px;background:#fff;box-shadow:0 24px 70px rgba(43,35,31,.22)}.detail-dialog::backdrop{background:rgba(34,31,29,.42)}.detail-dialog-head{padding:18px 22px;display:flex;align-items:center;justify-content:space-between;gap:16px;border-bottom:1px solid #ebe3de}.detail-dialog-head h3{margin:0;font-size:18px}.detail-close{width:36px;height:36px;padding:0;border:1px solid #ddd3cd;background:#fff;color:#4d4642;box-shadow:none;font-size:21px;line-height:1}.detail-body{padding:18px 22px}.detail-meta{margin:0 0 12px;color:var(--muted);font-size:12px}.detail-log{max-height:55vh;margin:0;padding:16px;overflow:auto;border:1px solid #e5ded9;border-radius:6px;background:#fafafa;color:#36312e;font:12px/1.65 Consolas,"Yu Gothic",monospace;white-space:pre-wrap;overflow-wrap:anywhere}.detail-download{display:inline-flex;margin-top:14px;color:#a9431d;font-size:13px;font-weight:700}.header-actions{display:flex;align-items:center;gap:12px}.help-menu{position:relative}.help-menu summary{display:flex;align-items:center;gap:7px;padding:8px 11px;color:#5d514b;font-size:13px;font-weight:800;cursor:pointer;list-style:none}.help-menu summary::-webkit-details-marker{display:none}.help-menu summary:before{content:"?";display:grid;place-items:center;width:21px;height:21px;border:1px solid #d9c9c0;border-radius:50%;color:var(--brand);font-size:12px}.help-menu summary:after{content:"⌄";color:#9a8174;font-size:12px}.help-menu[open] summary{color:var(--brand)}.help-menu-panel{position:absolute;z-index:20;top:calc(100% + 12px);right:0;width:280px;padding:10px;background:#fff;border:1px solid #e8ddd7;border-radius:8px;box-shadow:0 18px 45px rgba(54,42,36,.16)}.help-menu-label{margin:8px 10px 4px;color:#9b8c84;font-size:10px;font-weight:800}.help-menu a{display:block;padding:9px 10px;border-radius:6px;color:#403a37;font-size:13px;font-weight:700;text-decoration:none}.help-menu a:hover,.help-menu a[aria-current="page"]{background:#fff2ea;color:var(--brand-dark)}.help-view{min-height:640px;padding:38px 46px;background:#fff;border:1px solid var(--line);border-radius:16px;box-shadow:0 10px 28px rgba(64,58,54,.06)}.help-view[hidden]{display:none}.help-back{display:inline-flex;margin-bottom:22px;color:#a9431d;font-size:13px;font-weight:800;text-decoration:none}.help-heading{padding-bottom:25px;border-bottom:1px solid #eee5df}.help-heading p{margin:0 0 8px;color:var(--brand);font-size:12px;font-weight:800}.help-heading h1{margin:0;font-size:31px;line-height:1.4}.help-document{max-width:920px;margin-top:30px;color:#403a37;font-size:14px;line-height:1.9}.help-document h1{margin:0 0 28px;font-size:28px}.help-document h2{margin:38px 0 15px;padding-bottom:8px;border-bottom:1px solid #eee5df;font-size:21px}.help-document h3{margin:28px 0 10px;font-size:17px}.help-document p{margin:10px 0}.help-document ul,.help-document ol{margin:10px 0;padding-left:24px}.help-document li{margin:5px 0}.help-document code{padding:2px 5px;border-radius:4px;background:#f5f2f0;color:#8c3f22;font:12px/1.6 Consolas,"Yu Gothic",monospace}.help-document pre{margin:14px 0;padding:17px;overflow:auto;border:1px solid #e8e1dc;border-radius:6px;background:#f8f8f8;color:#38322f;font:12px/1.7 Consolas,"Yu Gothic",monospace;white-space:pre-wrap}.help-table-wrap{margin:16px 0;overflow-x:auto;border:1px solid #e7ded8;border-radius:8px}.help-document table{width:100%;border-collapse:collapse;min-width:580px}.help-document th,.help-document td{padding:11px 13px;border-bottom:1px solid #eee6e1;text-align:left;vertical-align:top}.help-document th{background:#fff8f4;color:#675a53;font-size:12px}.help-document tr:last-child td{border-bottom:0}.help-check{display:flex;gap:10px;margin:7px 0}.help-check:before{content:"□";color:var(--brand);font-size:17px}.help-loading{color:var(--muted)}.footer{display:flex;align-items:center;justify-content:center;gap:16px;flex-wrap:wrap}.footer .copyright{padding-left:16px;border-left:1px solid #d8d3cf}@media(max-width:600px){.site-header{align-items:flex-start}.header-actions{gap:2px}.help-menu-panel{position:fixed;top:76px;right:12px;left:12px;width:auto}.help-menu summary{padding:4px}.help-menu summary:after{display:none}.help-view{padding:26px 20px}.help-heading h1{font-size:24px}.detail-dialog-head,.detail-body{padding:15px}.footer{gap:7px}.footer .copyright{width:100%;padding-left:0;border-left:0}}
</style>
<style>
.overview-endpoints{display:flex;align-items:baseline;flex-wrap:wrap;gap:6px 14px;margin-top:6px}
.overview-endpoints span{font-size:12px;font-weight:700;white-space:nowrap}
@media(max-width:600px){
  .site-header .brand{gap:8px}
  .site-header .brand img{width:78px}
  .site-header .brand-meta{flex-wrap:wrap;gap:3px 6px}
  .site-header .brand-title{max-width:none;padding-left:0;border-left:0;line-height:1.35}
  .site-header .help-menu summary{white-space:nowrap}
  .hero-panel{display:grid;grid-template-columns:auto minmax(0,1fr);gap:5px 12px}
  .hero-panel .hero-icon{grid-row:span 2}
  .hero-panel strong{font-size:16px}
  .hero-panel small{grid-column:2;margin-top:0}
  .history-table,.history-table tbody{display:block;min-width:0}
  .history-table thead{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
  .history-table tbody tr{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:5px 10px;padding:12px 14px;border-bottom:1px solid #eee7e2}
  .history-table tbody tr:last-child{border-bottom:0}
  .history-table tbody td{padding:0 4px;border:0;overflow-wrap:anywhere}
  .history-table td:nth-child(n+3),.history-table .empty-history{grid-column:1/-1}
}
</style>
</head>
<body class="__AUTO_INSTALL_CLASS____UPLOAD_AREA_CLASS__">
<header class="site-header"><div class="brand"><a href="/" aria-label="管理画面へ戻る"><img src="/assets/onehr-logo.svg" alt="One人事"></a><div class="brand-meta"><div class="brand-title">駅すぱあと アップグレード管理</div><span class="version">v1.0.30</span></div></div><div class="header-actions"><details class="help-menu"><summary>ヘルプ</summary><nav class="help-menu-panel" aria-label="ヘルプ文書"><p class="help-menu-label">製品・日常運用</p><a href="/?help=overview" data-help-key="overview">製品概要・機能紹介</a><a href="/?help=daily" data-help-key="daily">日常運用手順</a><a href="/?help=changelog" data-help-key="changelog">更新履歴</a><p class="help-menu-label">導入・管理</p><a href="/?help=install" data-help-key="install">導入手順</a><a href="/?help=production" data-help-key="production">本番導入手順</a><a href="/?help=operations" data-help-key="operations">運用仕様</a><a href="/?help=checklist" data-help-key="checklist">本番導入チェックリスト</a></nav></details></div></header>
<main class="wrap">
  <div id="dashboard-view">
  <section class="hero">
    <div class="hero-copy"><p class="eyebrow">運用状況と更新履歴</p><h1>駅すぱあとの更新状況を、<br><em>ひと目で確認。</em></h1><p class="lead">アップデートの実行結果を、対象パッケージごとにわかりやすく確認できます。</p><div class="steps"><span><b>1</b>システム状態を確認</span><span><b>2</b>更新履歴を確認</span><span><b>3</b>処理内容を確認</span></div></div>
    <div class="hero-panel"><div class="hero-icon">✓</div><strong>アップデート履歴</strong><small class="auto-mode-visible">これまでの更新結果を<br>一覧で確認できます。</small><small class="auto-mode-hidden">これまでの更新結果を<br>一覧で確認できます。</small></div>
  </section>
  <section class="overview" aria-label="現在の稼働状況">
    <div class="overview-item overview-system"><span class="overview-label">システム状態</span><span id="system-state" class="system-badge running">確認中</span><div class="overview-endpoints"><span id="api-port">API ポート 確認中</span><span id="web-port">管理 HTTPS 確認中</span></div><button id="route-test" class="health-test" type="button">経路探索テスト</button><p id="route-test-result" class="health-test-result" aria-live="polite"></p></div>
    <div class="overview-item overview-package"><span class="overview-label">適用中のバージョン</span><span id="current-package" class="overview-value">確認中</span></div>
    <div class="overview-item overview-updated"><span class="overview-label">最終更新日時</span><span id="last-updated" class="overview-value">確認中</span></div>
  </section>
  <section class="card upload-card">
    <div class="card-head"><div><p class="section-kicker">更新パッケージ</p><h2>パッケージをアップロード</h2></div><p class="auto-mode-visible">アップロード後すぐに適用するか、設定時刻に自動で適用するかを選択できます。</p><p class="auto-mode-hidden">アップロードしたパッケージは、設定時刻に自動で適用されます。</p></div>
    <form id="upload"><div class="upload-zone"><label class="upload-label" for="package"><strong>更新パッケージを選択</strong><small>exp-web-service-YYYYMMDD_XXXX-linux_x86_64.tar.gz</small></label><input id="package" type="file" accept=".gz,application/gzip" required></div><div class="upload-actions"><p class="schedule-note">アップロードしたパッケージは、設定時刻に自動で適用されます。</p><label class="auto-option"><input id="auto" type="checkbox">アップロード後すぐにインストール</label><button id="send" type="submit">アップロードを実行</button></div></form><div id="status" aria-live="polite"></div>
  </section>
  <section class="card history-card">
    <div class="card-head"><div><p class="section-kicker">実行履歴</p><h2>処理履歴</h2></div><p>アップデートと API ポート変更の結果を表示します。</p></div>
    <div class="history-table-wrap"><table class="history-table"><thead><tr><th class="history-time">処理日時</th><th class="history-result">ステータス</th><th class="history-package">対象</th><th class="history-message">結果メッセージ</th></tr></thead><tbody id="history-body"><tr><td class="empty-history" colspan="4">処理履歴を確認しています。</td></tr></tbody></table></div>
  </section>
  <dialog id="detail-dialog" class="detail-dialog"><div class="detail-dialog-head"><h3>詳細ログ</h3><button id="detail-close" class="detail-close" type="button" aria-label="閉じる">×</button></div><div class="detail-body"><p id="detail-meta" class="detail-meta"></p><pre id="detail-log" class="detail-log">詳細ログを取得しています。</pre><a id="detail-download" class="detail-download" href="#">詳細ログをダウンロード</a></div></dialog>
  </div>
  <section id="help-view" class="help-view" hidden><a class="help-back" href="/">管理画面へ戻る</a><header class="help-heading"><p>ヘルプ文書</p><h1 id="help-title">文書を確認しています。</h1></header><article id="help-content" class="help-document"><p class="help-loading">文書を読み込んでいます。</p></article></section>
  <footer class="footer"><span>駅すぱあと自動更新ツール　バージョン 1.0.30</span><span class="copyright">© OneHR Co., Ltd. 無断転載・複製を禁じます。</span></footer>
</main>
<script>
const statusBox=document.getElementById('status'),form=document.getElementById('upload'),send=document.getElementById('send'),fileBox=document.getElementById('package'),autoBox=document.getElementById('auto'),historyBody=document.getElementById('history-body'),systemState=document.getElementById('system-state'),currentPackage=document.getElementById('current-package'),lastUpdated=document.getElementById('last-updated'),routeTest=document.getElementById('route-test'),routeTestResult=document.getElementById('route-test-result'),detailDialog=document.getElementById('detail-dialog'),detailClose=document.getElementById('detail-close'),detailMeta=document.getElementById('detail-meta'),detailLog=document.getElementById('detail-log'),detailDownload=document.getElementById('detail-download');
const heroEyebrow=document.querySelector('.hero .eyebrow'),heroTitle=document.querySelector('.hero h1'),heroLead=document.querySelector('.hero .lead'),heroSteps=document.querySelector('.hero .steps'),heroPanelTitle=document.querySelector('.hero-panel strong'),heroPanelNotes=document.querySelectorAll('.hero-panel small');
let shortcutKey='',shortcutCount=0,installWatching=false;
const uploadInitiallyVisible=__UPLOAD_INITIAL__;
const helpDocuments={daily:{title:'日常運用手順',format:'markdown'},overview:{title:'製品概要・機能紹介',format:'markdown'},changelog:{title:'更新履歴',format:'plain'},install:{title:'導入手順',format:'markdown'},production:{title:'本番導入手順',format:'markdown'},operations:{title:'運用仕様',format:'markdown'},checklist:{title:'本番導入チェックリスト',format:'checklist'}};
const helpKey=new URLSearchParams(location.search).get('help'),dashboardView=document.getElementById('dashboard-view'),helpView=document.getElementById('help-view'),helpTitle=document.getElementById('help-title'),helpContent=document.getElementById('help-content');
function appendInline(parent,text){const parts=text.split(/(`[^`]+`)/g);parts.forEach(part=>{if(part.startsWith('`')&&part.endsWith('`')){const code=document.createElement('code');code.textContent=part.slice(1,-1);parent.appendChild(code)}else parent.appendChild(document.createTextNode(part))})}
function renderMarkdown(text){helpContent.replaceChildren();const lines=text.replace(/\r/g,'').split('\n');let index=0;while(index<lines.length){const line=lines[index];if(!line.trim()){index++;continue}if(line.startsWith('```')){const block=[];index++;while(index<lines.length&&!lines[index].startsWith('```'))block.push(lines[index++]);index++;const pre=document.createElement('pre'),code=document.createElement('code');code.textContent=block.join('\n');pre.appendChild(code);helpContent.appendChild(pre);continue}const heading=line.match(/^(#{1,3})\s+(.+)$/);if(heading){const element=document.createElement('h'+heading[1].length);appendInline(element,heading[2]);helpContent.appendChild(element);index++;continue}if(line.trim().startsWith('|')&&index+1<lines.length&&/^\s*\|?\s*:?-+/.test(lines[index+1])){const table=document.createElement('table'),wrap=document.createElement('div'),head=document.createElement('thead'),body=document.createElement('tbody');wrap.className='help-table-wrap';const cells=value=>value.trim().replace(/^\||\|$/g,'').split('|').map(item=>item.trim());const headerRow=document.createElement('tr');cells(line).forEach(value=>{const th=document.createElement('th');appendInline(th,value);headerRow.appendChild(th)});head.appendChild(headerRow);index+=2;while(index<lines.length&&lines[index].trim().startsWith('|')){const row=document.createElement('tr');cells(lines[index]).forEach(value=>{const td=document.createElement('td');appendInline(td,value);row.appendChild(td)});body.appendChild(row);index++}table.append(head,body);wrap.appendChild(table);helpContent.appendChild(wrap);continue}const bullet=line.match(/^\s*[-*]\s+(.+)$/),ordered=line.match(/^\s*\d+\.\s+(.+)$/);if(bullet||ordered){const list=document.createElement(ordered?'ol':'ul'),pattern=ordered?/^\s*\d+\.\s+(.+)$/:/^\s*[-*]\s+(.+)$/;while(index<lines.length){const item=lines[index].match(pattern);if(!item)break;const li=document.createElement('li');appendInline(li,item[1]);list.appendChild(li);index++}helpContent.appendChild(list);continue}const paragraph=document.createElement('p');appendInline(paragraph,line);helpContent.appendChild(paragraph);index++}}
function renderPlain(text,format){helpContent.replaceChildren();text.replace(/\r/g,'').split('\n').forEach((line,index)=>{if(!line.trim())return;if(format==='checklist'&&/^\[ \]/.test(line)){const item=document.createElement('div');item.className='help-check';item.textContent=line.replace(/^\[ \]\s*/, '');helpContent.appendChild(item);return}const dated=line.match(/^\d{4}-\d{2}-\d{2}\s+バージョン/);const element=document.createElement(index===0?'h1':format==='checklist'||dated?'h2':'p');appendInline(element,line);helpContent.appendChild(element)})}
async function initializeHelp(){const meta=helpDocuments[helpKey];if(!meta)return false;dashboardView.hidden=true;helpView.hidden=false;helpTitle.textContent=meta.title;document.title=meta.title+' | 駅すぱあと アップグレード管理';document.querySelectorAll('[data-help-key]').forEach(link=>{if(link.dataset.helpKey===helpKey)link.setAttribute('aria-current','page')});try{const response=await fetch('/api/help-document?doc='+encodeURIComponent(helpKey),{cache:'no-store'});if(!response.ok)throw new Error('help');const text=await response.text();if(meta.format==='markdown')renderMarkdown(text);else renderPlain(text,meta.format)}catch(error){helpContent.replaceChildren();const message=document.createElement('p');message.className='error';message.textContent='ヘルプ文書を読み込めませんでした。運用担当者へ連絡してください。';helpContent.appendChild(message)}return true}
function status(text,kind=''){statusBox.className=kind;statusBox.textContent=text}
function setHeroMode(uploadVisible){
  if(uploadVisible){heroEyebrow.textContent='駅すぱあとアップデート管理';heroTitle.innerHTML='駅すぱあとを、<br><em>簡単・確実にアップデート。</em>';heroLead.textContent='更新パッケージのアップロードから適用結果の確認まで、この画面で一元管理できます。';heroSteps.innerHTML='<span><b>1</b>パッケージを選択</span><span><b>2</b>パッケージを確認</span><span><b>3</b>更新結果を確認</span>';heroPanelTitle.textContent='自動アップデート';heroPanelNotes.forEach(note=>note.innerHTML=note.classList.contains('auto-mode-visible')?'すぐに実行するか、<br>設定時刻に実行するかを選べます。':'設定時刻に<br>自動でアップデートします。')}
  else{heroEyebrow.textContent='運用状況と更新履歴';heroTitle.innerHTML='駅すぱあとの更新状況を、<br><em>ひと目で確認。</em>';heroLead.textContent='アップデートの実行結果を、対象パッケージごとにわかりやすく確認できます。';heroSteps.innerHTML='<span><b>1</b>システム状態を確認</span><span><b>2</b>更新履歴を確認</span><span><b>3</b>処理内容を確認</span>';heroPanelTitle.textContent='アップデート履歴';heroPanelNotes.forEach(note=>note.innerHTML='これまでの更新結果を<br>一覧で確認できます。')}
}
function setUploadAreaVisibility(visible){document.body.classList.toggle('upload-area-visible',visible);setHeroMode(visible);if(visible)status('更新パッケージのアップロード画面を表示しました。','ok');else{fileBox.value='';autoBox.checked=false;statusBox.textContent='';statusBox.className=''}}
document.addEventListener('keydown',event=>{if(event.repeat||event.ctrlKey||event.altKey||event.metaKey)return;const key=event.key.toLowerCase();if(key!=='u'&&key!=='h'){shortcutKey='';shortcutCount=0;return}if(shortcutKey===key)shortcutCount+=1;else{shortcutKey=key;shortcutCount=1}if(shortcutCount===10){setUploadAreaVisibility(key==='u');shortcutKey='';shortcutCount=0}});
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function addCell(row,text,className=''){const cell=document.createElement('td');cell.textContent=text;if(className)cell.className=className;row.appendChild(cell);return cell}
function renderHistory(data){
  systemState.className='system-badge '+data.system.state;
  systemState.textContent=data.system.label;
  const versionParts=[];
  if(data.currentPackage)versionParts.push(data.currentPackage);
  if(data.engineVersion&&(!data.currentPackage||!data.currentPackage.includes(data.engineVersion)))versionParts.push('engineVersion '+data.engineVersion+(data.currentPackage?'':'（既存導入）'));
  currentPackage.textContent=versionParts.join(' / ')||'適用中のバージョンを確認できません。';
  lastUpdated.textContent=data.lastUpdated||'本ツールによる更新履歴はありません。';
  historyBody.replaceChildren();
  if(!data.history.length){
    const row=document.createElement('tr');
    const cell=addCell(row,'表示できる処理履歴はありません。','empty-history');
    cell.colSpan=4;
    historyBody.appendChild(row);
    return;
  }
  data.history.forEach(item=>{
    const row=document.createElement('tr');
    addCell(row,item.startedAt);
    const resultCell=addCell(row,'');
    const badge=document.createElement('span');
    badge.className='result-badge '+item.status;
    badge.textContent=item.status==='success'?'成功':item.status==='failure'?'失敗':'実行中';
    resultCell.appendChild(badge);
    addCell(row,item.package,item.type==='port-change'?'':'package-name');
    const messageCell=addCell(row,item.message,item.status==='failure'?'failure-message':'');
    if(item.detailKey){
      const detailButton=document.createElement('button');
      detailButton.type='button';
      detailButton.className='detail-button';
      detailButton.dataset.key=item.detailKey;
      detailButton.textContent='詳細ログ';
      messageCell.appendChild(document.createElement('br'));
      messageCell.appendChild(detailButton);
    }
    historyBody.appendChild(row);
  });
}
async function openDetail(key){detailMeta.textContent='詳細ログを確認しています。';detailLog.hidden=false;detailLog.textContent='詳細ログを取得しています。';detailDownload.href='/api/history-detail?key='+encodeURIComponent(key)+'&mode=download';detailDownload.hidden=true;detailDialog.showModal();try{const metaResponse=await fetch('/api/history-detail?key='+encodeURIComponent(key)+'&mode=meta',{cache:'no-store'});if(!metaResponse.ok)throw new Error('meta');const meta=await metaResponse.json();detailMeta.textContent='ログサイズ: '+meta.size.toLocaleString('ja-JP')+' バイト';detailDownload.hidden=false;if(meta.inline){const logResponse=await fetch('/api/history-detail?key='+encodeURIComponent(key)+'&mode=view',{cache:'no-store'});if(!logResponse.ok)throw new Error('view');detailLog.textContent=await logResponse.text()}else{detailLog.textContent='詳細ログが大きいため、ダウンロードして確認してください。'}}catch(error){detailMeta.textContent='詳細ログを取得できませんでした。';detailLog.textContent='運用担当者へ連絡してください。'}}
detailClose.addEventListener('click',()=>detailDialog.close());
historyBody.addEventListener('click',event=>{const button=event.target.closest('.detail-button');if(button)openDetail(button.dataset.key)});
routeTest.addEventListener('click',async()=>{routeTest.disabled=true;routeTestResult.className='health-test-result';routeTestResult.textContent='東京から新宿を検索しています。';try{const response=await fetch('/api/route-test',{cache:'no-store'}),data=await response.json();routeTestResult.textContent=response.ok?'区間: '+data.from+' → '+data.to+' / 検索結果: '+data.courseCount+'経路 / データバージョン: '+data.engineVersion+' / 応答時間: '+data.elapsedMs+' ms':data.message;routeTestResult.className='health-test-result '+(response.ok?'ok':'error')}catch(error){routeTestResult.textContent='経路探索テストを実行できませんでした。';routeTestResult.className='health-test-result error'}finally{routeTest.disabled=false}});
const apiPortStatus=document.getElementById('api-port'),webPortStatus=document.getElementById('web-port');
function renderPorts(apiPort,webPort){
  apiPortStatus.textContent='API ポート '+(Number.isInteger(apiPort)?apiPort:'未確認');
  webPortStatus.textContent='管理 HTTPS '+(Number.isInteger(webPort)?webPort:'未確認');
}
async function loadHistory(){const response=await fetch('/api/history',{cache:'no-store'});if(!response.ok)throw new Error('history');const data=await response.json();renderHistory(data);renderPorts(data.system.apiPort,data.system.webPort)}
async function watchInstall(){if(installWatching)return;installWatching=true;let activeSeen=false;try{await wait(1000);for(let count=0;count<900;count++){await loadHistory();const response=await fetch('/api/update-status',{cache:'no-store'}),data=await response.json();if(data.active)activeSeen=true;if(!data.active&&(activeSeen||count>=5)){if(data.result===0)status('自動更新タスクが正常終了しました。アップデート履歴で結果を確認してください。','ok');else status('自動更新タスクが失敗しました。アップデート履歴で対象パッケージと結果を確認してください。','error');await loadHistory();return}await wait(2000)}status('自動更新タスクの監視時間を超えました。アップデート履歴を確認してください。','error')}finally{installWatching=false}}
async function upload(force){const file=fileBox.files[0],headers={'Content-Type':'application/gzip','X-Ekispert-Auto':autoBox.checked?'1':'0','X-Ekispert-Force':force?'1':'0'},response=await fetch('/api/upload?filename='+encodeURIComponent(file.name),{method:'POST',headers,body:file}),data=await response.json();if(response.status===409&&data.confirm&&confirm(data.message+'\n強制してアップロードしますか。'))return upload(true);status(data.message,response.ok?'ok':'error');await loadHistory();if(response.ok&&data.watch)watchInstall()}
form.addEventListener('submit',async event=>{event.preventDefault();if(!fileBox.files.length)return;send.disabled=true;status('アップロードを確認しています。');try{await upload(false)}catch(error){status('アップロード中に通信エラーが発生しました。','error')}finally{send.disabled=false}});
setHeroMode(uploadInitiallyVisible);
async function initializeHistory(){await loadHistory();const response=await fetch('/api/update-status',{cache:'no-store'}),data=await response.json();if(data.active)watchInstall()}
initializeHelp().then(helpActive=>{if(!helpActive)initializeHistory().catch(()=>{systemState.className='system-badge error';systemState.textContent='確認できません';renderPorts(null,null);currentPackage.textContent='確認できません';lastUpdated.textContent='確認できません';historyBody.innerHTML='<tr><td class="empty-history" colspan="4">処理履歴を取得できませんでした。</td></tr>'})});
</script>
</body>
</html>
HTML
}

collect_history() {
  local output="$1" log_file record_file
  : > "$output"
  while IFS= read -r log_file; do
    awk -v OFS='\t' '
      /\[更新\] 更新開始: / {
        if (active) print started, substr($0,1,19), "failure", package, "更新処理の完了を確認できませんでした。", "1"
        started=substr($0,1,19); detail=$0; sub(/^.*更新開始: /,"",detail); split(detail,parts,", "); package=parts[1]; active=1; next
      }
      active && /\[ERROR\] \[更新\] / {
        message=$0; sub(/^.*\[更新\] /,"",message); print started, substr($0,1,19), "failure", package, message, "1"; active=0; next
      }
      active && /\[更新\] 更新完了: / {
        print started, substr($0,1,19), "success", package, "正常にアップデートが完了しました。", "1"; active=0
      }
      END { if (active) print started, "-", "failure", package, "更新処理の完了を確認できませんでした。", "1" }
    ' "$log_file" >> "$output"
  done < <(find "$LOG_DIR" -maxdepth 1 -type f -name '????-??.log' -print 2>/dev/null | sort)
  while IFS= read -r record_file; do
    awk -F '\t' -v OFS='\t' 'NF >= 5 {
      completed=($2 == "" ? "-" : $2)
      type=($6 == "port-change" ? "port-change" : "update")
      print $1,completed,$3,$4,$5,"2",type
    }' "$record_file" >> "$output"
  done < <(find "$HISTORY_DIR" -maxdepth 1 -type f -name '*.tsv' -print 2>/dev/null | sort)
  sort -t $'\t' -k1,1r -k6,6r "$output" -o "$output"
}

serve_history() {
  local collected current_package='' last_updated='' engine_version='' dataversion='' install_completed='' system_state='error' system_label='確認が必要' update_state first='yes' api_port=null web_port=null
  local started completed state package message source type
  collected="$(mktemp)"
  collect_history "$collected"
  dataversion=''
  if [[ -n "$EEED_PORT" ]]; then
    dataversion="$(curl -fsS --connect-timeout 3 "http://127.0.0.1:$EEED_PORT/v1/xml/dataversion" 2>/dev/null || true)"
  fi
  engine_version="$(printf '%s' "$dataversion" | sed -n 's/.*engineVersion="\([^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$engine_version" ]]; then api_port=$EEED_PORT; fi
  if valid_eeed_port "${EKISPERT_WEB_LISTEN_PORT:-}"; then web_port=$EKISPERT_WEB_LISTEN_PORT; fi
  if [ -n "$engine_version" ] && ! awk -F '\t' '$7 != "port-change" { found=1; exit } END { exit !found }' "$collected"; then
    install_completed="$(grep -h '\[導入\] Linux 導入完了$' "$LOG_DIR"/????-??.log 2>/dev/null | tail -n 1 | cut -c 1-19)"
    if [ -n "$install_completed" ]; then
      printf '%s\t%s\tsuccess\t既存導入（engineVersion %s）\t既存の駅すぱあとを確認し、自動アップグレードツールの導入が完了しました。\t0\n' "$install_completed" "$install_completed" "$engine_version" >> "$collected"
    fi
  fi
  current_package="$(awk -F '\t' '$3 == "success" && $7 != "port-change" { print $4; exit }' "$collected")"
  last_updated="$(awk -F '\t' '$3 == "success" && $7 != "port-change" { print $2; exit }' "$collected")"
  update_state="$(systemctl show ekispert-auto-update.service -p ActiveState --value 2>/dev/null || printf 'failed')"
  case "$update_state" in
    active|activating|reloading) system_state='running'; system_label='アップデート実行中' ;;
    *)
      if [ -n "$engine_version" ]; then
        system_state='normal'; system_label='正常稼働中'
      fi
      ;;
  esac
  send_header '200 OK' 'application/json; charset=utf-8'
  printf '{"system":{"state":"%s","label":"%s","apiPort":%s,"webPort":%s},"currentPackage":"%s","engineVersion":"%s","lastUpdated":"%s","history":[' "$system_state" "$system_label" "$api_port" "$web_port" "$(json_escape_value "$current_package")" "$(json_escape_value "$engine_version")" "$(json_escape_value "$last_updated")"
  while IFS=$'\t' read -r started completed state package message source type; do
    [ -n "$started" ] || continue
    [ "$completed" != '-' ] || completed=''
    type=${type:-update}
    history_key="$started|$type|$package"
    [ "${previous_key:-}" != "$history_key" ] || continue
    previous_key="$history_key"
    [ "$first" = 'yes' ] || printf ','
    detail_key="$(printf '%s' "$started" | tr -cd '0-9')"
    detail_log="$LOG_DIR/${started:0:7}.log"
    if [[ "$type" == port-change ]] || [ "${#detail_key}" -ne 14 ] || ! grep -Fq "$started [INFO] [更新] 更新開始: " "$detail_log" 2>/dev/null; then detail_key=''; fi
    printf '{"startedAt":"%s","completedAt":"%s","status":"%s","type":"%s","package":"%s","message":"%s","detailKey":"%s"}' "$(json_escape_value "$started")" "$(json_escape_value "$completed")" "$state" "$type" "$(json_escape_value "$package")" "$(json_escape_value "$message")" "$detail_key"
    first='no'
  done < "$collected"
  printf ']}'
  rm -f "$collected"
}

serve_history_detail() {
  local key="$1" mode="$2" timestamp log_file extracted size
  if [[ ! "$key" =~ ^[0-9]{14}$ ]]; then send_json '400 Bad Request' '{"message":"詳細ログの指定が不正です。"}'; return; fi
  case "$mode" in meta|view|download) ;; *) send_json '400 Bad Request' '{"message":"詳細ログの取得方法が不正です。"}'; return ;; esac
  timestamp="${key:0:4}-${key:4:2}-${key:6:2} ${key:8:2}:${key:10:2}:${key:12:2}"
  log_file="$LOG_DIR/${key:0:4}-${key:4:2}.log"
  if [ ! -f "$log_file" ]; then send_json '404 Not Found' '{"message":"詳細ログが見つかりません。"}'; return; fi
  extracted="$(mktemp)"
  awk -v target="$timestamp" '
    index($0, target " [INFO] [更新] 更新開始: ") == 1 { active=1 }
    active && index($0, target " [INFO] [更新] 更新開始: ") != 1 && substr($0,21) ~ /^\[INFO\] \[更新\] 更新開始: / { exit }
    active {
      print
      if (substr($0,21) ~ /^\[INFO\] \[更新\] 更新完了: / || substr($0,21) ~ /^\[ERROR\] \[更新\] /) exit
    }
  ' "$log_file" > "$extracted"
  if [ ! -s "$extracted" ]; then rm -f "$extracted"; send_json '404 Not Found' '{"message":"詳細ログが見つかりません。"}'; return; fi
  size="$(wc -c < "$extracted" | tr -d ' ')"
  case "$mode" in
    meta) send_json '200 OK' "{\"size\":$size,\"inline\":$([ "$size" -le "$DETAIL_INLINE_LIMIT" ] && printf true || printf false)}" ;;
    view)
      if [ "$size" -gt "$DETAIL_INLINE_LIMIT" ]; then send_json '413 Content Too Large' '{"message":"詳細ログが大きいため、ダウンロードしてください。"}'
      else send_header '200 OK' 'text/plain; charset=utf-8'; cat "$extracted"
      fi
      ;;
    download)
      printf 'HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: attachment; filename="ekispert-update-%s.log"\r\nContent-Length: %s\r\nConnection: close\r\n\r\n' "$key" "$size"
      cat "$extracted"
      ;;
  esac
  rm -f "$extracted"
}

serve_route_test() {
  local result started_ms completed_ms elapsed_ms course_count engine_version
  result="$(mktemp)"
  started_ms="$(date +%s%3N)"
  if [[ -n "$EEED_PORT" ]] && curl -fsS --connect-timeout 15 "http://127.0.0.1:$EEED_PORT/v1/xml/search/course/extreme?viaList=22828:22741&answerCount=1" > "$result" 2>/dev/null \
    && grep -q '<Course' "$result" \
    && grep -q '<Name>東京</Name>' "$result" \
    && grep -q '<Name>新宿</Name>' "$result"; then
    completed_ms="$(date +%s%3N)"
    elapsed_ms=$((completed_ms - started_ms))
    course_count="$(grep -o '<Course' "$result" | wc -l | tr -d ' ')"
    engine_version="$(sed -n 's/.*engineVersion="\([^"]*\)".*/\1/p' "$result" | head -n 1)"
    if [ -z "$engine_version" ]; then rm -f "$result"; log ERROR '経路探索テスト失敗: engineVersion を確認できません。'; send_json '503 Service Unavailable' '{"message":"経路探索結果のバージョンを確認できませんでした。"}'; return; fi
    rm -f "$result"
    log INFO "経路探索テスト成功: 東京→新宿, 経路数=$course_count, engineVersion=$engine_version, 応答=${elapsed_ms}ms"
    send_json '200 OK' "{\"message\":\"経路探索に成功しました。\",\"from\":\"東京\",\"to\":\"新宿\",\"courseCount\":$course_count,\"engineVersion\":\"$engine_version\",\"elapsedMs\":$elapsed_ms}"
  else
    rm -f "$result"
    log ERROR '経路探索テスト失敗: 東京から新宿'
    send_json '503 Service Unavailable' '{"message":"東京から新宿の経路探索に失敗しました。"}'
  fi
}

serve_help_document() {
  local key="$1" document=''
  case "$key" in
    daily) document="$HELP_DIR/お客様向け日常運用手順書.md" ;;
    overview) document="$HELP_DIR/README.md" ;;
    changelog) document="$HELP_DIR/UPDATELOG.txt" ;;
    install) document="$HELP_DIR/導入手順.md" ;;
    production) document="$HELP_DIR/本番導入手順書.md" ;;
    operations) document="$HELP_DIR/運用仕様.md" ;;
    checklist) document="$HELP_DIR/本番導入チェックリスト.txt" ;;
    *) send_json '404 Not Found' '{"message":"指定されたヘルプ文書が見つかりません。"}'; return ;;
  esac
  if [ ! -f "$document" ]; then send_json '404 Not Found' '{"message":"ヘルプ文書が配置されていません。"}'; return; fi
  send_header '200 OK' 'text/plain; charset=utf-8'
  cat "$document"
}

serve_upload() {
  local filename="$1" temp incoming_hash item item_name latest='' identical='' force="$FORCE_UPLOAD" auto="$AUTO_INSTALL"
  if [[ ! "$filename" =~ ^exp-web-service-[0-9]{8}_[0-9]+-linux_x86_64\.tar\.gz$ ]]; then send_json '400 Bad Request' '{"message":"駅すぱあと Linux 版の許可されたパッケージ名を選択してください。"}'; return; fi
  if [[ ! "$CONTENT_LENGTH" =~ ^[0-9]+$ ]] || [ "$CONTENT_LENGTH" -le 0 ]; then send_json '400 Bad Request' '{"message":"アップロード内容が不正です。"}'; return; fi
  temp="$(mktemp "$INBOX_DIR/.upload-XXXXXXXX.part")"
  head -c "$CONTENT_LENGTH" > "$temp"
  if [ "$(wc -c < "$temp")" -ne "$CONTENT_LENGTH" ]; then rm -f "$temp"; send_json '400 Bad Request' '{"message":"アップロード内容が途中で終了しました。"}'; return; fi
  incoming_hash="$(sha256sum "$temp" | awk '{print $1}')"
  for item in "$INBOX_DIR"/exp-web-service-*-linux_x86_64.tar.gz; do
    [ -f "$item" ] || continue
    item_name="$(basename "$item")"
    if [ -z "$latest" ] || [[ "$item_name" > "$latest" ]]; then latest="$item_name"; fi
    if [ -z "$identical" ] && [ "$(sha256sum "$item" | awk '{print $1}')" = "$incoming_hash" ]; then identical="$(basename "$item")"; fi
  done
  if [ -n "$identical" ] && [ "$force" != '1' ]; then rm -f "$temp"; log WARN "同一パッケージの強制再インストール確認待ち: $filename, 既存=$identical, 自動実行=$auto"; send_json '409 Conflict' "{\"message\":\"同一の更新パッケージが既に存在します: $identical\",\"confirm\":true}"; return; fi
  if [ -n "$latest" ] && [[ "$latest" > "$filename" || "$latest" = "$filename" ]] && [ "$force" != '1' ]; then rm -f "$temp"; log WARN "新しい既存パッケージの確認待ち: $filename, 既存=$latest, 自動実行=$auto"; send_json '409 Conflict' "{\"message\":\"Linux 側には同じ日付以降のパッケージが存在します: $latest\",\"confirm\":true}"; return; fi
  if [ -n "$latest" ]; then
    local replace_dir="$ARCHIVE_DIR/web-replaced/$(date +%Y%m%d%H%M%S)"
    mkdir -p "$replace_dir"
    for item in "$INBOX_DIR"/exp-web-service-*-linux_x86_64.tar.gz; do [ ! -f "$item" ] || mv "$item" "$replace_dir/"; done
    log INFO "既存パッケージを退避しました: $replace_dir"
  fi
  mv "$temp" "$INBOX_DIR/$filename"
  log INFO "アップロード完了: $filename, SHA256=$incoming_hash, 自動実行=$auto, 強制=$force"
  if [ "$auto" = '1' ]; then
    if systemctl start --no-block ekispert-auto-update.service >> "$LOG_FILE" 2>&1; then log INFO "自動更新タスクを起動しました: $filename"; send_json '200 OK' '{"message":"アップロードを完了し、自動更新タスクを起動しました。アップデート履歴を自動更新します。","watch":true}'; else log ERROR "自動更新タスクを起動できませんでした: $filename"; send_json '500 Internal Server Error' '{"message":"アップロードは完了しましたが、自動更新タスクを起動できませんでした。運用ログを確認してください。"}'; fi
  else send_json '200 OK' '{"message":"アップロードを完了しました。定期タスクの実行時に更新されます。"}'; fi
}

serve_update_status() {
  local active='false' result state
  state="$(systemctl show ekispert-auto-update.service -p ActiveState --value 2>/dev/null || printf 'failed')"
  case "$state" in active|activating|reloading) active='true' ;; esac
  result="$(systemctl show ekispert-auto-update.service -p ExecMainStatus --value 2>/dev/null || printf '1')"
  [[ "$result" =~ ^[0-9]+$ ]] || result='1'
  send_json '200 OK' "{\"active\":$active,\"state\":\"$state\",\"result\":$result}"
}

IFS=' ' read -r REQUEST_METHOD REQUEST_TARGET _ || exit 0
while IFS= read -r header_line; do
  header_line="${header_line%$'\r'}"
  [ -n "$header_line" ] || break
  case "${header_line,,}" in
    content-length:*) CONTENT_LENGTH="${header_line#*: }" ;;
    x-ekispert-auto:*) AUTO_INSTALL="${header_line#*: }" ;;
    x-ekispert-force:*) FORCE_UPLOAD="${header_line#*: }" ;;
  esac
done
[ "$WEB_AUTO_INSTALL_VISIBLE" = 'yes' ] || AUTO_INSTALL='0'
request_path="${REQUEST_TARGET%%\?*}"
request_query=''
[ "$request_path" = "$REQUEST_TARGET" ] || request_query="${REQUEST_TARGET#*\?}"
case "$request_path" in
  /) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; send_header '200 OK' 'text/html; charset=utf-8'; render_page ;;
  /assets/onehr-logo.svg) [ "$REQUEST_METHOD" = 'GET' ] || exit 0; send_header '200 OK' 'image/svg+xml'; cat "$KIT_DIR/web/onehr-logo.svg" ;;
  /api/history) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; serve_history ;;
  /api/history-detail) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; detail_key=''; detail_mode='meta'; [[ "$request_query" =~ (^|\&)key=([0-9]{14})($|\&) ]] && detail_key="${BASH_REMATCH[2]}"; [[ "$request_query" =~ (^|\&)mode=(meta|view|download)($|\&) ]] && detail_mode="${BASH_REMATCH[2]}"; serve_history_detail "$detail_key" "$detail_mode" ;;
  /api/help-document) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; help_key=''; [[ "$request_query" =~ (^|\&)doc=([a-z-]+)($|\&) ]] && help_key="${BASH_REMATCH[2]}"; serve_help_document "$help_key" ;;
  /api/route-test) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; serve_route_test ;;
  /api/update-status) [ "$REQUEST_METHOD" = 'GET' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; serve_update_status ;;
  /api/upload) [ "$REQUEST_METHOD" = 'POST' ] || { send_json '405 Method Not Allowed' '{"message":"許可されない操作です。"}'; exit 0; }; filename=''; [[ "$request_query" =~ (^|\&)filename=(exp-web-service-[0-9]{8}_[0-9]+-linux_x86_64\.tar\.gz)($|\&) ]] && filename="${BASH_REMATCH[2]}"; serve_upload "$filename" ;;
  *) send_json '404 Not Found' '{"message":"対象が見つかりません。"}' ;;
esac
