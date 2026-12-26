<!-- [KANO_PLUGIN_START] 新面孔UI一键在线安装 -->
<!-- [KANO_META] sid=新面孔UI一键在线安装;v=0.0.0 -->
<!-- @plugin-ver:v0.4.6   @compat:0.3.x,1.0.19,1.0.21,1.0.22
     新面孔UI一键在线安装（完全公开版，无需授权码）。
     直接从公开 GitHub 仓库下载源码归档并运行包内 install.sh --update。
     不再有任何授权码输入框、授权服务器校验、下载签名或一机一码绑定。 -->
<style>
#NFINST_root{--ni-acc:#4f8cff;--ni-acc2:#2ee6d6;--ni-ok:#34d17a;--ni-bad:#ff5c5c;--ni-warn:#f5b841;--ni-txt:#eaf1f8;--ni-sub:#93a4b8;--ni-line:rgba(126,178,255,.18);width:100%;margin-top:12px;box-sizing:border-box;font-size:12.5px;color:var(--ni-txt);line-height:1.45}
#NFINST_root *,#NFINST_root *::before,#NFINST_root *::after{box-sizing:border-box;margin:0;padding:0}
#NFINST_root button{font-family:inherit;border:none;color:inherit;cursor:pointer;background:none}
#NFINST_root .ni-card{position:relative;border-radius:14px;padding:13px 14px;background:linear-gradient(135deg,rgba(79,140,255,.16),rgba(18,24,38,.62) 55%,rgba(46,230,214,.08));border:1px solid var(--ni-line);box-shadow:0 4px 18px rgba(0,0,0,.35),inset 0 1px 0 rgba(255,255,255,.06);overflow:hidden}
#NFINST_root .ni-hd{display:flex;align-items:center;gap:10px}
#NFINST_root .ni-ic{width:34px;height:34px;flex:0 0 34px;border-radius:11px;display:flex;align-items:center;justify-content:center;font-size:17px;background:linear-gradient(135deg,var(--ni-acc),var(--ni-acc2))}
#NFINST_root .ni-tt{display:flex;flex-direction:column;gap:2px;min-width:0}
#NFINST_root .ni-tt .t{font-weight:700;font-size:13.5px;letter-spacing:.4px}
#NFINST_root .ni-tt .s{font-size:10.5px;color:var(--ni-sub)}
#NFINST_root .ni-badge{margin-left:auto;display:inline-flex;align-items:center;gap:6px;font-size:11px;font-weight:600;padding:4px 11px;border-radius:20px;border:1px solid rgba(140,140,140,.28);background:rgba(0,0,0,.24);white-space:nowrap}
#NFINST_root .ni-badge .dot{width:8px;height:8px;border-radius:50%;background:var(--ni-warn)}
#NFINST_root .ni-badge.ok{border-color:rgba(52,209,122,.42);background:rgba(52,209,122,.10)}
#NFINST_root .ni-badge.ok .dot{background:var(--ni-ok)}
#NFINST_root .ni-rows{margin-top:10px;display:grid;gap:6px}
#NFINST_root .ni-row{display:flex;align-items:center;gap:8px;font-size:11.5px}
#NFINST_root .ni-row .k{color:var(--ni-sub);flex:0 0 62px}
#NFINST_root .ni-row .v{font-weight:600;color:#dbe8ff;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#NFINST_root .ni-btns{margin-top:10px;display:flex;gap:8px;flex-wrap:wrap}
#NFINST_root .ni-btn{display:inline-flex;align-items:center;justify-content:center;height:34px;padding:0 14px;border-radius:10px;font-size:12px;font-weight:600;border:1px solid rgba(126,178,255,.3);background:rgba(79,140,255,.10);color:#bcd7ff}
#NFINST_root .ni-btn.pri{border-color:transparent;background:linear-gradient(135deg,var(--ni-acc),var(--ni-acc2));color:#04121c}
#NFINST_root .ni-btn:disabled{opacity:.42;cursor:not-allowed}
#NFINST_root .ni-bar{margin-top:10px;height:6px;border-radius:4px;background:rgba(127,127,127,.2);overflow:hidden;display:none}
#NFINST_root .ni-bar.show{display:block}
#NFINST_root .ni-bar i{display:block;height:6px;border-radius:4px;width:0;background:linear-gradient(90deg,var(--ni-acc),var(--ni-acc2));transition:width .3s}
#NFINST_root .ni-note{margin-top:10px;padding:8px 10px;border-radius:9px;background:rgba(79,140,255,.08);border:1px solid var(--ni-line);font-size:11px;line-height:1.65;color:var(--ni-sub)}
#NFINST_root .ni-note-t{font-weight:700;color:#cfe0ff;margin-bottom:3px}
#NFINST_root .ni-note-c{word-break:break-word}
#NFINST_root .ni-msg{margin-top:9px;font-size:11px;color:var(--ni-sub);line-height:1.6;word-break:break-all;min-height:14px}
#NFINST_root .ni-msg.ok{color:#7ef0c0}
#NFINST_root .ni-msg.bad{color:#ff9a9a}
#NFINST_root .ni-msg.warn{color:#ffd48a}
</style>
<script>
(() => {
    if (document.querySelector('#NFINST_root')) return
    const DEV = '/data/plugins/u60pro-devui'
    const REPO = 'qqqmyj/U60Pro-newface'
    const BRANCH = 'main'
    const VERSION_URLS = [
        `https://fastly.jsdelivr.net/gh/${REPO}@${BRANCH}/VERSION`,
        `https://cdn.jsdelivr.net/gh/${REPO}@${BRANCH}/VERSION`,
        `https://raw.githubusercontent.com/${REPO}/${BRANCH}/VERSION`
    ]
    const ARCHIVE_URLS = [
        `https://cdn.gh-proxy.com/https://github.com/${REPO}/archive/refs/heads/${BRANCH}.tar.gz`,
        `https://codeload.github.com/${REPO}/tar.gz/refs/heads/${BRANCH}`,
        `https://gh-proxy.com/https://github.com/${REPO}/archive/refs/heads/${BRANCH}.tar.gz`
    ]
    // 版本比较（v0.4.6：多源汇总时用来取最高版本）
    const verNewer = (a, b) => {
        const pa = String(a || '').replace(/^v/, '').split('.').map(Number)
        const pb = String(b || '').replace(/^v/, '').split('.').map(Number)
        if (pa.some(isNaN)) return false
        if (pb.some(isNaN)) return true
        for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
            const d = (pa[i] || 0) - (pb[i] || 0)
            if (d) return d > 0
        }
        return false
    }
    const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
    const toast = (m, c) => (typeof createToast === 'function' ? createToast(esc(m), c) : null)
    const apiBase = () => (typeof KANO_baseURL !== 'undefined' && KANO_baseURL) ? KANO_baseURL : '/api'
    async function sh(cmd, timeoutMs) {
        const to = Number(timeoutMs) || 30000
        const h = {}
        const ch = (typeof common_headers !== 'undefined' && common_headers) ? common_headers : null
        if (ch) for (const k in ch) if (ch[k] != null && ch[k] !== '') h[k] = ch[k]
        if (!h.authorization && !h.Authorization) {
            let st = null
            try { st = localStorage.getItem('kano_sms_token') || localStorage.getItem('kano_auth') || localStorage.getItem('kano_token') } catch (e) {}
            if (st) h.authorization = st
        }
        try { const tok = localStorage.getItem('kano_device_token'); if (tok) h['X-Device-Token'] = tok } catch (e) {}
        h['Content-Type'] = 'application/json'
        const res = await window.fetch(`${apiBase()}/run_shell`, {
            method: 'POST', headers: h, body: JSON.stringify({ cmd: String(cmd), timeout: to })
        })
        if (res.status === 401) throw new Error('UFI-TOOLS 未登录或登录已过期，请在后台重新登录后刷新页面')
        const txt = await res.text()
        let d = null
        try { d = JSON.parse(txt) } catch (e) {}
        if (!d) throw new Error('后台返回异常：' + txt.slice(0, 80))
        if (d.success === false || d.error === 'unauthorized') throw new Error(String(d.content || d.reason || '执行失败'))
        return String(d.content == null ? '' : d.content)
    }
    let busy = false, phase = '', msgCls = '', localVer = '', remoteVer = ''
    const $ = s => document.querySelector(s)
    const H = `
<div id="NFINST_root">
  <div class="ni-card">
    <div class="ni-hd">
      <span class="ni-ic">⬇</span>
      <span class="ni-tt"><span class="t">新面孔UI一键在线安装</span><span class="s">公开源 · 无需授权码</span></span>
      <span class="ni-badge" id="ni_badge"><span class="dot"></span><span id="ni_badge_t">检测中</span></span>
    </div>
    <div class="ni-rows">
      <div class="ni-row"><span class="k">当前版本</span><span class="v" id="ni_cur">-</span></div>
      <div class="ni-row"><span class="k">远端版本</span><span class="v" id="ni_rem">未检测</span></div>
      <div class="ni-row"><span class="k">来源</span><span class="v">闲鱼:爱哭小鬼</span></div>
    </div>
    <div class="ni-note">
      <div class="ni-note-t">更新说明</div>
      <div class="ni-note-c">本版新增：长按电源键菜单里的「重启至 OpenWrt」（设备装有 openwrt-Mu5250 时才显示，未装自动隐藏）；版本检查改为多源汇总取最高（单一 CDN 缓存滞后时不再误报已是最新）；并延续 WiFi 休眠自动断网、息屏轮询降频与安装完成后自动重载更新桥。</div>
    </div>
    <div class="ni-btns">
      <button class="ni-btn pri" id="ni_go">一键在线安装</button>
      <button class="ni-btn" id="ni_chk">检查更新</button>
    </div>
    <div class="ni-bar" id="ni_bar"><i id="ni_bari"></i></div>
    <div class="ni-msg" id="ni_msg"></div>
  </div>
</div>`
    const paint = () => {
        const b = $('#ni_badge_t'); if (b) b.textContent = busy ? '进行中' : (remoteVer ? '可安装' : '待检测')
        const badge = $('#ni_badge'); if (badge) badge.className = 'ni-badge' + (remoteVer ? ' ok' : '')
        const cur = $('#ni_cur'); if (cur) cur.textContent = localVer || '-'
        const rem = $('#ni_rem'); if (rem) rem.textContent = remoteVer || '未检测'
        const m = $('#ni_msg'); if (m) { m.className = 'ni-msg' + (msgCls ? ' ' + msgCls : ''); m.textContent = phase }
        const go = $('#ni_go'); if (go) go.disabled = busy
        const ck = $('#ni_chk'); if (ck) ck.disabled = busy
        const bar = $('#ni_bar'); if (bar) bar.className = 'ni-bar' + (busy ? ' show' : '')
    }
    async function probe() {
        try {
            const v = await sh(`cat ${DEV}/VERSION 2>/dev/null || true`, 15000)
            localVer = String(v || '').trim()
        } catch (e) { localVer = '' }
    }
    async function check() {
        if (busy) return
        busy = true; phase = '正在检查远端版本…'; msgCls = ''; paint()
        try {
            // 多源汇总取最高：各源缓存节奏不同（jsDelivr 的 @main 分支缓存最长 12h），
            // 只认第一个成功的源会在它滞后时把「远端版本」显示成旧号。
            let got = ''
            for (const u of VERSION_URLS) {
                try {
                    const v = String(await sh(`curl -skL --connect-timeout 10 --max-time 25 '${u}?t='$(date +%s) | head -c 64`, 35000) || '').trim()
                    if (/^v?\d/.test(v)) {
                        const vv = v.split(/\s/)[0]
                        if (!got || verNewer(vv, got)) got = vv
                    }
                } catch (e) {}
            }
            if (!got) throw new Error('连不上公开源，请检查网络后重试')
            remoteVer = got
            await probe()
            phase = '远端 ' + got + '，当前 ' + (localVer || '未安装')
            msgCls = 'ok'
        } catch (e) {
            remoteVer = ''
            phase = e.message || '检查失败'; msgCls = 'bad'
        }
        busy = false; paint()
    }
    async function install() {
        if (busy) return
        busy = true; phase = '正在下载公开安装包…'; msgCls = ''; paint()
        try {
            await sh('rm -rf /tmp/nfinst && mkdir -p /tmp/nfinst', 15000)
            let ok = ''
            let last = ''
            for (const u of ARCHIVE_URLS) {
                try {
                    const out = String(await sh(`curl -fkL --connect-timeout 10 --max-time 240 -o /tmp/nfinst/pkg.tar.gz '${u}' 2>/tmp/nfinst/dl.err; echo RC=$?; stat -c %s /tmp/nfinst/pkg.tar.gz 2>/dev/null`, 960000) || '')
                    const m = /RC=(\d+)/.exec(out)
                    if (m && m[1] === '0') { ok = u; break }
                    last = (m ? 'curl rc=' + m[1] : '下载失败') + ' ' + out.slice(0, 80)
                } catch (e) { last = e.message || String(e) }
            }
            if (!ok) throw new Error('安装包下载失败' + (last ? '：' + last : ''))
            phase = '正在解包校验…'; paint()
            const chk = String(await sh(`gzip -t /tmp/nfinst/pkg.tar.gz || echo rc=gz; rm -rf /tmp/nfinst/stage; mkdir -p /tmp/nfinst/stage; tar -xzf /tmp/nfinst/pkg.tar.gz -C /tmp/nfinst/stage || echo rc=tar; T=$(ls /tmp/nfinst/stage 2>/dev/null | head -1); [ -d "/tmp/nfinst/stage/$T" ] && { mv /tmp/nfinst/stage/$T/* /tmp/nfinst/stage/ 2>/dev/null; rmdir /tmp/nfinst/stage/$T 2>/dev/null; }; [ -f /tmp/nfinst/stage/install.sh ] && [ -d /tmp/nfinst/stage/plugin ] && { if [ -f /tmp/nfinst/stage/SHA256SUMS ]; then ( cd /tmp/nfinst/stage && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) && echo STAGE-OK || echo rc=sha; else echo STAGE-OK; fi; } || echo rc=st`, 120000) || '')
            if (/rc=sha/.test(chk)) throw new Error('安装包内容校验失败（SHA256SUMS 不匹配）')
            if (!/STAGE-OK/.test(chk)) throw new Error('安装包解包失败：' + String(chk).replace(/\s+/g, ' ').slice(0, 80))
            phase = '正在安装（服务会重启一次，属正常）…'; paint()
            await sh(`rm -rf /tmp/nfinst/run; mkdir -p /tmp/nfinst/run; : > /tmp/nfinst/run/install.log; cd /tmp/nfinst/stage && nohup sh install.sh --update > /tmp/nfinst/run/install.log 2>&1 </dev/null & echo STARTED`, 30000)
            const t0 = Date.now()
            let log = ''
            for (;;) {
                await new Promise(r => setTimeout(r, 2000))
                try {
                    log = String(await sh(`cat /tmp/nfinst/run/install.log 2>/dev/null | tail -c 4000; echo; cat ${DEV}/.nf-install-result 2>/dev/null`, 15000) || '')
                } catch (e) {
                    if (Date.now() - t0 > 420000) break
                    phase = '服务正在重启，等待恢复…'; paint(); continue
                }
                if (/INSTALL-OK|INSTALL-WARN|FATAL:/.test(log)) break
                phase = `安装中…已等待 ${Math.round((Date.now() - t0) / 1000)} 秒`; paint()
                if (Date.now() - t0 > 420000) break
            }
            await probe()
            if (/INSTALL-OK/.test(log)) {
                phase = '安装完成：' + (localVer || remoteVer || '新版本'); msgCls = 'ok'
                if (typeof toast === 'function') toast('新面孔安装完成', 'green')
            } else if (/INSTALL-WARN/.test(log) || /^WARN:/m.test(log)) {
                phase = '安装完成（屏幕程序需重启后生效）：' + (localVer || remoteVer || '新版本'); msgCls = 'warn'
            } else if (/FATAL:/.test(log)) {
                const mf = /FATAL:\s*(.+)/.exec(log)
                throw new Error('安装失败：' + (mf ? mf[1] : '未知原因'))
            } else {
                throw new Error('安装超时，请稍后查看状态')
            }
        } catch (e) {
            phase = e.message || '安装失败'; msgCls = 'bad'
            if (typeof toast === 'function') toast(phase, 'red')
        }
        busy = false; paint()
    }
    function bind() {
        const go = $('#ni_go'); if (go) go.onclick = () => install()
        const ck = $('#ni_chk'); if (ck) ck.onclick = () => check()
    }
    const ANCHORS = ['#UFIADB_root', '#NET_SIG_MONITOR', '.devices-mon', '#TTYD', '.status-container']
    function pickAnchor() {
        for (const s of ANCHORS) {
            const el = document.querySelector(s)
            if (!el || el.querySelector('#NFINST_root')) continue
            try {
                const st = window.getComputedStyle ? getComputedStyle(el) : null
                if (st && (st.display === 'none' || st.visibility === 'hidden')) continue
            } catch (e) {}
            return el
        }
        return null
    }
    function mountAt(node) {
        if (document.querySelector('#NFINST_root')) return true
        const box = document.createElement('div')
        box.innerHTML = H
        const el = box.firstElementChild
        if (!el) return false
        if (node && node.insertAdjacentElement) node.insertAdjacentElement('afterend', el)
        else document.body.insertBefore(el, document.body.firstChild)
        bind(); paint()
        probe().then(() => paint()).catch(() => paint())
        return true
    }
    let tries = 0
    const iv = setInterval(() => {
        tries++
        const a = pickAnchor()
        if (a) { clearInterval(iv); mountAt(a); return }
        if (tries > 40) { clearInterval(iv); mountAt(null) }
    }, 400)
})();
</script>
<!-- [KANO_PLUGIN_END] 新面孔UI一键在线安装 -->
