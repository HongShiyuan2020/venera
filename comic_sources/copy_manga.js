class CopyManga extends ComicSource {

    name = "拷贝漫画"

    key = "copy_manga"

    version = "1.5.0"

    minAppVersion = "1.6.0"

    url = "https://raw.githubusercontent.com/HongShiyuan2020/venera/master/comic_sources/copy_manga.js"

    static defaultCopyRegion = "0"

    static defaultImageQuality = "1500"

    static defaultApiUrl = "api.copy202601.com"

    static defaultWebDomain = "www.manga2026.xyz"

    static fallbackWebDomains = [
        "www.manga2026.xyz",
        "www.copy20.com",
        "www.copy5000.com",
    ]

    static defaultAppVersion = "3.1.1"

    static searchApi = "/api/kb/web/searchcl/comics"

    static webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    _dynamicApiUrl = null
    _dynamicWebDomain = null
    _appVersion = CopyManga.defaultAppVersion
    _api210CooldownUntil = 0
    _cachedReqId = ""
    _cachedReqIdAt = 0
    _webKeyCache = {}

    get appVersion() {
        return this._appVersion || CopyManga.defaultAppVersion
    }

    get headers() {
        let token = this.loadData("token");
        let secret = "M2FmMDg1OTAzMTEwMzJlZmUwNjYwNTUwYTA1NjNhNTM="

        let now = new Date(Date.now());
        let year = now.getFullYear();
        let month = (now.getMonth() + 1).toString().padStart(2, '0');
        let day = now.getDate().toString().padStart(2, '0');
        let ts = Math.floor(now.getTime() / 1000).toString()

        if (!token) {
            token = "";
        } else {
            token = " " + token;
        }

        let sig = Convert.hmacString(
            Convert.decodeBase64(secret),
            Convert.encodeUtf8(ts),
            "sha256"
        )

        let ver = this.appVersion;

        return {
            "User-Agent": `COPY/${ver}`,
            "source": "copyApp",
            "deviceinfo": this.deviceinfo,
            "dt": `${year}.${month}.${day}`,
            "platform": "3",
            "referer": `com.copymanga.app-${ver}`,
            "version": ver,
            "device": this.device,
            "pseudoid": this.pseudoid,
            "Accept": "application/json",
            "region": this.copyRegion,
            "authorization": `Token${token}`,
            "umstring": "b4c89ca4104ea9a97750314d791520ac",
            "x-auth-timestamp": ts,
            "x-auth-signature": sig,
        }
    }

    get deviceinfo() {
        let info = this.loadData("_deviceinfo");
        if (!info) {
            info = CopyManga.generateDeviceInfo();
            this.saveData("_deviceinfo", info);
        }
        return info;
    }

    get device() {
        let dev = this.loadData("_device");
        if (!dev) {
            dev = CopyManga.generateDevice();
            this.saveData("_device", dev);
        }
        return dev;
    }

    get pseudoid() {
        let pid = this.loadData("_pseudoid");
        if (!pid) {
            pid = CopyManga.generatePseudoid();
            this.saveData("_pseudoid", pid);
        }
        return pid;
    }

    static generateDeviceInfo() {
        return `${randomInt(1000000, 9999999)}V-${randomInt(1000, 9999)}`;
    }

    static generateDevice() {
        function randCharA() {
            return String.fromCharCode(65 + randomInt(0, 25));
        }
        function randDigit() {
            return String.fromCharCode(48 + randomInt(0, 9));
        }
        return (
            randCharA() +
            randCharA() +
            randDigit() +
            randCharA() + "." +
            randDigit() +
            randDigit() +
            randDigit() +
            randDigit() +
            randDigit() +
            randDigit() + "." +
            randDigit() +
            randDigit() +
            randDigit()
        );
    }

    static generatePseudoid() {
        const chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
        let pseudoid = '';
        for (let i = 0; i < 16; i++) {
            pseudoid += chars.charAt(randomInt(0, chars.length - 1));
        }
        return pseudoid;
    }

    clearDeviceInfo() {
        this.deleteData("_deviceinfo");
        this.deleteData("_device");
        this.deleteData("_pseudoid");
    }

    afterRequest() {
        let autoClear = true;
        try {
            autoClear = this.loadSetting('auto_clear_device_info') !== false;
        } catch (_) {
            autoClear = true;
        }
        if (autoClear) {
            this.clearDeviceInfo();
        }
    }

    async networkGet(url, headers) {
        try {
            return await Network.get(url, headers);
        } finally {
            this.afterRequest();
        }
    }

    async networkPost(url, headers, data) {
        try {
            return await Network.post(url, headers, data);
        } finally {
            this.afterRequest();
        }
    }

    get apiUrl() {
        let configured = "";
        try {
            configured = (this.loadSetting('base_url') || "").trim();
        } catch (_) {
            configured = "";
        }
        // Automatically migrate legacy slow default host unless the user set a custom host
        if (!configured || configured === "api.copy2000.online") {
            let dynamicHost = this._dynamicApiUrl || this.loadData("_dynamic_api_url") || CopyManga.defaultApiUrl;
            return `https://${dynamicHost}`;
        }
        return `https://${configured.replace(/^https?:\/\//, '').replace(/\/+$/, '')}`;
    }

    get webDomain() {
        let configured = "";
        try {
            configured = (this.loadSetting('web_domain') || "").trim();
        } catch (_) {
            configured = "";
        }
        if (configured && configured !== CopyManga.defaultWebDomain) {
            return configured.replace(/^https?:\/\//, '').replace(/\/+$/, '');
        }
        return this._dynamicWebDomain || this.loadData("_dynamic_web_domain") || CopyManga.defaultWebDomain;
    }

    get webBaseUrl() {
        return `https://${this.webDomain}`;
    }

    get chapterChannel() {
        try {
            return this.loadSetting('chapter_channel') || 'web_first';
        } catch (_) {
            return 'web_first';
        }
    }

    get copyRegion() {
        try {
            return this.loadSetting('region') || CopyManga.defaultCopyRegion;
        } catch (_) {
            return CopyManga.defaultCopyRegion;
        }
    }

    get imageQuality() {
        try {
            return this.loadSetting('image_quality') || CopyManga.defaultImageQuality;
        } catch (_) {
            return CopyManga.defaultImageQuality;
        }
    }

    isApiIn210Cooldown() {
        return Date.now() < this._api210CooldownUntil;
    }

    markApi210(bodyText) {
        let isLongBan = false;
        let waitSeconds = 0;
        try {
            let parsed = JSON.parse(bodyText || "{}");
            let msg = String(parsed.message || parsed.results?.detail || "");
            if (
                msg.includes("破解") ||
                msg.includes("更新最新APP") ||
                msg.includes("1小時") ||
                msg.includes("1小时")
            ) {
                isLongBan = true;
            }
            let match = msg.match(/(\d+)\s*seconds/i);
            if (match && match[1]) {
                waitSeconds = parseInt(match[1], 10);
            }
        } catch (_) {
        }
        if (isLongBan) {
            // Avoid hammering the 1-hour-flagged App API on every chapter switch
            this._api210CooldownUntil = Date.now() + 10 * 60 * 1000;
        } else if (waitSeconds > 5) {
            this._api210CooldownUntil = Date.now() + Math.min(waitSeconds, 120) * 1000;
        }
        return { isLongBan, waitSeconds };
    }

    async getReqID() {
        if (this.copyRegion === "0") {
            return "";
        }
        // Cache reqId for 5 minutes to avoid an extra blocking network round-trip per chapter
        if (this._cachedReqId && (Date.now() - this._cachedReqIdAt) < 5 * 60 * 1000) {
            return this._cachedReqId;
        }
        const reqIdUrl = "https://marketing.aiacgn.com/api/v2/adopr/query3/?format=json&ident=200100001";
        let reqId = "";
        try {
            const response = await this.networkGet(reqIdUrl, this.headers);
            if (response.status === 200) {
                const data = JSON.parse(response.body);
                reqId = data?.results?.request_id || "";
                if (reqId) {
                    this._cachedReqId = reqId;
                    this._cachedReqIdAt = Date.now();
                }
            }
        } catch (_) {
        }
        return reqId;
    }

    static hexToBytes(hexStr) {
        let len = Math.floor(hexStr.length / 2);
        let bytes = new Uint8Array(len);
        for (let i = 0; i < len; i++) {
            bytes[i] = parseInt(hexStr.substr(i * 2, 2), 16);
        }
        return bytes;
    }

    static decryptWebPayload(encryptedStr, keyStr) {
        if (!encryptedStr || encryptedStr.length <= 16 || !keyStr || keyStr.length !== 16) {
            throw "Invalid encrypted payload or AES key";
        }
        let ivStr = encryptedStr.substring(0, 16);
        let cipherHex = encryptedStr.substring(16);
        let cipherBytes = CopyManga.hexToBytes(cipherHex);
        let keyBuf = Convert.encodeUtf8(keyStr);
        let ivBuf = Convert.encodeUtf8(ivStr);
        let decrypted = Convert.decryptAesCbc(cipherBytes.buffer, keyBuf, ivBuf);
        if (!decrypted) {
            throw "AES-CBC decryption failed";
        }
        let view = new Uint8Array(decrypted);
        if (view.length === 0) {
            throw "Empty decrypted buffer";
        }
        // Venera's Convert.decryptAesCbc returns raw CBC blocks without stripping PKCS7 padding
        let pad = view[view.length - 1];
        let validPad = pad >= 1 && pad <= 16 && pad <= view.length;
        if (validPad) {
            for (let i = view.length - pad; i < view.length; i++) {
                if (view[i] !== pad) {
                    validPad = false;
                    break;
                }
            }
        }
        let unpadded = validPad ? view.slice(0, view.length - pad) : view;
        return Convert.decodeUtf8(unpadded.buffer);
    }

    getWebCandidateHosts() {
        let hosts = [];
        let primary = this.webDomain;
        if (primary) hosts.push(primary);
        for (let h of CopyManga.fallbackWebDomains) {
            if (!hosts.includes(h)) hosts.push(h);
        }
        return hosts;
    }

    getCachedWebKey(host) {
        if (this._webKeyCache[host]) {
            return this._webKeyCache[host];
        }
        let saved = this.loadData("_web_disposable_keys");
        if (saved && typeof saved === "object" && saved[host]) {
            this._webKeyCache[host] = saved[host];
            return saved[host];
        }
        return null;
    }

    saveCachedWebKey(host, key) {
        if (!host || !key) return;
        this._webKeyCache[host] = key;
        let saved = this.loadData("_web_disposable_keys");
        if (!saved || typeof saved !== "object") {
            saved = {};
        }
        saved[host] = key;
        this.saveData("_web_disposable_keys", saved);
    }

    extractWebAesKeyFromHtml(html) {
        if (!html) return null;
        let mDisp = html.match(/class=["'][^"']*disposablePass[^"']*["'][^>]*disposable=["']([^"']{16})["']/i)
            || html.match(/disposable=["']([^"']{16})["']/i);
        if (mDisp && mDisp[1]) {
            return mDisp[1];
        }
        let mVar = html.match(/var\s+(?:ccy|dio|jojo)\s*=\s*["']([^"']{16})["']/i);
        if (mVar && mVar[1]) {
            return mVar[1];
        }
        return null;
    }

    async fetchWebComicPage(comicId, preferredHost) {
        let hosts = preferredHost
            ? [preferredHost, ...this.getWebCandidateHosts().filter(h => h !== preferredHost)]
            : this.getWebCandidateHosts();
        let lastErr = null;
        for (let host of hosts) {
            try {
                let res = await Network.get(`https://${host}/comic/${comicId}`, {
                    "User-Agent": CopyManga.webUA,
                    "Referer": `https://${host}/`,
                });
                if (res.status === 200 && res.body) {
                    let key = this.extractWebAesKeyFromHtml(res.body);
                    if (key) {
                        this.saveCachedWebKey(host, key);
                        return { host, html: res.body, key };
                    }
                    // Keep HTML even if disposable key is missing, try next host that has it
                    lastErr = `No disposable key on ${host}`;
                } else {
                    lastErr = `HTTP ${res.status} on ${host}`;
                }
            } catch (e) {
                lastErr = String(e);
            }
        }
        throw lastErr || "Failed to fetch CopyManga web comic page";
    }

    formatImageUrl(url) {
        if (!url) return "";
        // Replace cXXXx.<ext> quality suffix (used by App API and some web chapters)
        return url.replace(/([./])c\d+x\.[a-zA-Z]+$/, `$1c${this.imageQuality}x.webp`);
    }

    async loadEpViaWeb(comicId, epId) {
        let hosts = this.getWebCandidateHosts();
        let lastErr = null;

        for (let host of hosts) {
            try {
                let res = await Network.get(`https://${host}/comic/${comicId}/chapter/${epId}`, {
                    "User-Agent": CopyManga.webUA,
                    "Referer": `https://${host}/comic/${comicId}`,
                });
                if (res.status !== 200 || !res.body) {
                    lastErr = `Web chapter HTTP ${res.status} on ${host}`;
                    continue;
                }
                let mCk = res.body.match(/contentKey=["']([^"']+)["']/i);
                if (!mCk || !mCk[1]) {
                    lastErr = `No contentKey found on ${host}`;
                    continue;
                }
                let contentKey = mCk[1];

                // Build candidate AES keys: key in chapter HTML -> cached key for host -> fresh fetch from comic page -> legacy key
                let candidateKeys = [];
                let pageKey = this.extractWebAesKeyFromHtml(res.body);
                if (pageKey) {
                    this.saveCachedWebKey(host, pageKey);
                    candidateKeys.push(pageKey);
                }
                let cachedKey = this.getCachedWebKey(host);
                if (cachedKey && !candidateKeys.includes(cachedKey)) {
                    candidateKeys.push(cachedKey);
                }
                if (!candidateKeys.includes("xxxmanga.woo.key")) {
                    candidateKeys.push("xxxmanga.woo.key");
                }

                let parsedImages = null;
                for (let key of candidateKeys) {
                    try {
                        let jsonStr = CopyManga.decryptWebPayload(contentKey, key);
                        let arr = JSON.parse(jsonStr);
                        if (Array.isArray(arr) && arr.length > 0) {
                            parsedImages = arr;
                            this.saveCachedWebKey(host, key);
                            break;
                        }
                    } catch (_) {
                    }
                }

                // If cached key rotated or missing, fetch comic detail page once to obtain the current disposable key
                if (!parsedImages) {
                    try {
                        let pageInfo = await this.fetchWebComicPage(comicId, host);
                        let jsonStr = CopyManga.decryptWebPayload(contentKey, pageInfo.key);
                        let arr = JSON.parse(jsonStr);
                        if (Array.isArray(arr) && arr.length > 0) {
                            parsedImages = arr;
                        }
                    } catch (e) {
                        lastErr = `Web decrypt failed on ${host}: ${e}`;
                    }
                }

                if (parsedImages) {
                    let images = parsedImages
                        .map((item) => this.formatImageUrl(typeof item === "string" ? item : item.url))
                        .filter((u) => Boolean(u));
                    if (images.length > 0) {
                        return { images };
                    }
                }
            } catch (e) {
                lastErr = String(e);
            }
        }
        throw lastErr || "Web channel failed to load chapter";
    }

    async loadEpViaApp(comicId, epId) {
        let attempt = 0;
        const maxAttempts = 2;

        while (attempt < maxAttempts) {
            let reqId = await this.getReqID();
            let res = await this.networkGet(
                `${this.apiUrl}/api/v3/comic/${comicId}/chapter2/${epId}?in_mainland=true&request_id=${reqId}`,
                { ...this.headers }
            );

            if (res.status === 210) {
                let info = this.markApi210(res.body);
                this.clearDeviceInfo();
                if (info.isLongBan || attempt + 1 >= maxAttempts) {
                    throw `API_210: ${res.body}`;
                }
                // Only do a brief retry (<= 3s) instead of blocking 40 seconds
                let briefWait = info.waitSeconds > 0 && info.waitSeconds <= 3 ? info.waitSeconds * 1000 : 1200;
                await new Promise((resolve) => setTimeout(resolve, briefWait));
                attempt++;
                continue;
            }

            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`;
            }

            let data = JSON.parse(res.body);
            if (!data?.results?.chapter?.contents) {
                throw "Invalid chapter payload from App API";
            }

            let imagesUrls = data.results.chapter.contents.map((e) => this.formatImageUrl(e.url));
            let orders = data.results.chapter.words;
            let images = new Array(imagesUrls.length).fill("");
            if (Array.isArray(orders) && orders.length === imagesUrls.length) {
                for (let i = 0; i < imagesUrls.length; i++) {
                    images[orders[i]] = imagesUrls[i];
                }
            } else {
                images = imagesUrls;
            }

            return { images };
        }
        throw "App API chapter loading failed";
    }

    async loadInfoViaWeb(id) {
        let { host, html, key } = await this.fetchWebComicPage(id);
        let document = new HtmlDocument(html);
        let title = id;
        let cover = "";
        let authors = [];
        let tags = [];
        let updateTime = "";
        let status = "";
        let description = "";
        let subId = null;

        try {
            let h6 = document.querySelector(".comicParticulars-title-right h6");
            if (h6) title = h6.text.trim();

            let img = document.querySelector(".comicParticulars-left-img img");
            if (img) {
                cover = img.attributes["data-src"] || img.attributes["src"] || "";
            }

            let authorLinks = document.querySelectorAll('.comicParticulars-title-right a[href^="/author/"]');
            if (Object.keys(this.author_path_word_dict).length > 100) {
                this.author_path_word_dict = {};
            }
            for (let a of authorLinks) {
                let name = a.text.trim();
                let href = a.attributes["href"] || "";
                let pw = href.replace(/^\/author\//, "").trim();
                if (name) {
                    authors.push(name);
                    if (pw) this.author_path_word_dict[name] = pw;
                }
            }

            let tagLinks = document.querySelectorAll(".comicParticulars-tag a");
            for (let a of tagLinks) {
                let t = a.text.trim().replace(/^#/, "");
                if (t) tags.push(t);
            }

            let liList = document.querySelectorAll(".comicParticulars-title-right li");
            for (let li of liList) {
                let txt = li.text.trim();
                if (txt.includes("最後更新") || txt.includes("最后更新")) {
                    let span = li.querySelector(".comicParticulars-right-txt");
                    if (span) updateTime = span.text.trim();
                } else if (txt.includes("狀態") || txt.includes("状态")) {
                    let span = li.querySelector(".comicParticulars-right-txt");
                    if (span) status = span.text.trim();
                }
            }

            let intro = document.querySelector("p.intro");
            if (intro) description = intro.text.trim();

            let collectMatch = html.match(/collect\(['"]([a-f0-9-]{20,})['"]\)/i);
            if (collectMatch && collectMatch[1]) {
                subId = collectMatch[1];
            }
        } finally {
            document.dispose();
        }

        // Load full chapters list via /comicdetail/{id}/chapters
        let chRes = await Network.get(`https://${host}/comicdetail/${id}/chapters`, {
            "User-Agent": CopyManga.webUA,
            "Referer": `https://${host}/comic/${id}`,
            "dnts": "1",
        });
        if (chRes.status !== 200) {
            throw `Web chapters HTTP ${chRes.status}`;
        }
        let chJson = JSON.parse(chRes.body);
        let decStr = CopyManga.decryptWebPayload(chJson.results, key);
        let chData = JSON.parse(decStr);
        let groupsObj = chData.groups || {};
        let groupKeys = Object.keys(groupsObj);

        let chapters;
        if (this.isAppVersionAfter("1.3.0")) {
            chapters = new Map();
            for (let gk of groupKeys) {
                let grp = groupsObj[gk];
                let grpName = grp.name || gk;
                let eps = new Map();
                for (let ch of (grp.chapters || [])) {
                    eps.set(ch.id, ch.name);
                }
                if (eps.size > 0) {
                    chapters.set(grpName, eps);
                }
            }
        } else {
            chapters = new Map();
            for (let gk of groupKeys) {
                let grp = groupsObj[gk];
                for (let ch of (grp.chapters || [])) {
                    chapters.set(ch.id, ch.name);
                }
            }
        }

        return {
            title: title,
            cover: cover,
            description: description,
            tags: {
                "作者": authors,
                "更新": updateTime ? [updateTime] : [],
                "标签": tags,
                "状态": status ? [status] : [],
            },
            chapters: chapters,
            isFavorite: false,
            subId: subId,
            url: `https://${host}/comic/${id}`,
        };
    }

    init() {
        this.author_path_word_dict = {};
        let savedApi = this.loadData("_dynamic_api_url");
        if (savedApi) this._dynamicApiUrl = savedApi;
        let savedWeb = this.loadData("_dynamic_web_domain");
        if (savedWeb) this._dynamicWebDomain = savedWeb;
        let savedVer = this.loadData("_app_version");
        if (savedVer) this._appVersion = savedVer;

        this.refreshAppApi().catch(() => {});
        this.refreshSearchApi().catch(() => {});
    }

    account = {
        login: async (account, pwd) => {
            let salt = randomInt(1000, 9999)
            let base64 = Convert.encodeBase64(Convert.encodeUtf8(`${pwd}-${salt}`))
            let res = await this.networkPost(
                `${this.apiUrl}/api/v3/login`,
                {
                    ...this.headers,
                    "Content-Type": "application/x-www-form-urlencoded;charset=utf-8"
                },
                `username=${encodeURIComponent(account)}&password=${encodeURIComponent(base64)}\n&salt=${salt}&authorization=Token+`
            );
            if (res.status === 200) {
                let data = JSON.parse(res.body)
                let token = data.results.token
                this.saveData('token', token)
                return "ok"
            } else {
                throw `Invalid Status Code ${res.status}`
            }
        },
        logout: () => {
            this.deleteData('token')
        },
        registerWebsite: null
    }

    explore = [
        {
            title: "拷贝漫画",
            type: "singlePageWithMultiPart",
            load: async () => {
                let dataStr = await this.networkGet(
                    `${this.apiUrl}/api/v3/h5/homeIndex`,
                    this.headers
                )

                if (dataStr.status !== 200) {
                    throw `Invalid status code: ${dataStr.status}`
                }

                let data = JSON.parse(dataStr.body)

                function parseComic(comic) {
                    if (comic["comic"] !== null && comic["comic"] !== undefined) {
                        comic = comic["comic"]
                    }
                    let tags = []
                    if (comic["theme"] !== null && comic["theme"] !== undefined) {
                        tags = comic["theme"].map(t => t["name"])
                    }
                    let author = null

                    if (Array.isArray(comic["author"]) && comic["author"].length > 0) {
                        author = comic["author"][0]["name"]
                    }

                    return {
                        id: comic["path_word"],
                        title: comic["name"],
                        subTitle: author,
                        cover: comic["cover"],
                        tags: tags
                    }
                }

                let res = {}
                res["推荐"] = data["results"]["recComics"]["list"].map(parseComic)
                res["热门"] = data["results"]["hotComics"].map(parseComic)
                res["最新"] = data["results"]["newComics"].map(parseComic)
                res["完结"] = data["results"]["finishComics"]["list"].map(parseComic)
                res["今日排行"] = data["results"]["rankDayComics"]["list"].map(parseComic)
                res["本周排行"] = data["results"]["rankWeekComics"]["list"].map(parseComic)
                res["本月排行"] = data["results"]["rankMonthComics"]["list"].map(parseComic)

                return res
            }
        }
    ]

    static category_param_dict = {
        "全部": "",
        "愛情": "aiqing",
        "歡樂向": "huanlexiang",
        "冒險": "maoxian",
        "奇幻": "qihuan",
        "百合": "baihe",
        "校园": "xiaoyuan",
        "科幻": "kehuan",
        "東方": "dongfang",
        "耽美": "danmei",
        "生活": "shenghuo",
        "格鬥": "gedou",
        "轻小说": "qingxiaoshuo",
        "悬疑": "xuanyi",
        "其他": "qita",
        "神鬼": "shengui",
        "职场": "zhichang",
        "TL": "teenslove",
        "萌系": "mengxi",
        "治愈": "zhiyu",
        "長條": "changtiao",
        "四格": "sige",
        "节操": "jiecao",
        "舰娘": "jianniang",
        "竞技": "jingji",
        "搞笑": "gaoxiao",
        "伪娘": "weiniang",
        "热血": "rexue",
        "励志": "lizhi",
        "性转换": "xingzhuanhuan",
        "彩色": "COLOR",
        "後宮": "hougong",
        "美食": "meishi",
        "侦探": "zhentan",
        "AA": "aa",
        "音乐舞蹈": "yinyuewudao",
        "魔幻": "mohuan",
        "战争": "zhanzheng",
        "历史": "lishi",
        "异世界": "yishijie",
        "惊悚": "jingsong",
        "机战": "jizhan",
        "都市": "dushi",
        "穿越": "chuanyue",
        "恐怖": "kongbu",
        "C100": "comiket100",
        "重生": "chongsheng",
        "C99": "comiket99",
        "C101": "comiket101",
        "C97": "comiket97",
        "C96": "comiket96",
        "生存": "shengcun",
        "宅系": "zhaixi",
        "武侠": "wuxia",
        "C98": "C98",
        "C95": "comiket95",
        "FATE": "fate",
        "转生": "zhuansheng",
        "無修正": "Uncensored",
        "仙侠": "xianxia",
        "LoveLive": "loveLive"
    }

    category = {
        title: "拷贝漫画",
        parts: [
            {
                name: "拷贝漫画",
                type: "fixed",
                categories: ["排行"],
                categoryParams: ["ranking"],
                itemType: "category"
            },
            {
                name: "主题",
                type: "fixed",
                categories: Object.keys(CopyManga.category_param_dict),
                categoryParams: Object.values(CopyManga.category_param_dict),
                itemType: "category"
            }
        ]
    }

    categoryComics = {
        load: async (category, param, options, page) => {
            let category_url;
            if (category === "排行" || param === "ranking") {
                category_url = `${this.apiUrl}/api/v3/ranks?limit=30&offset=${(page - 1) * 30}&_update=true&type=1&audience_type=${options[0]}&date_type=${options[1]}`
            } else {
                if (category !== undefined && category !== null) {
                    param = CopyManga.category_param_dict[category] || "";
                }
                options = options.map(e => e.replace("*", "-"))
                category_url = `${this.apiUrl}/api/v3/comics?limit=30&offset=${(page - 1) * 30}&ordering=${options[1]}&theme=${param}&top=${options[0]}`
            }

            let res = await this.networkGet(
                category_url,
                this.headers
            )
            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`
            }

            let data = JSON.parse(res.body)

            function parseComic(comic) {
                let sort = null
                let popular = 0
                let rise_sort = 0;
                if (comic["sort"] !== null && comic["sort"] !== undefined) {
                    sort = comic["sort"]
                    rise_sort = comic["rise_sort"]
                    popular = comic["popular"]
                }

                if (comic["comic"] !== null && comic["comic"] !== undefined) {
                    comic = comic["comic"]
                }
                let tags = []
                if (comic["theme"] !== null && comic["theme"] !== undefined) {
                    tags = comic["theme"].map(t => t["name"])
                }
                let author = null
                let author_num = 0
                if (Array.isArray(comic["author"]) && comic["author"].length > 0) {
                    author = comic["author"][0]["name"]
                    author_num = comic["author"].length
                }

                if (sort !== null) {
                    return {
                        id: comic["path_word"],
                        title: comic["name"],
                        subTitle: author,
                        cover: comic["cover"],
                        tags: tags,
                        description: `${sort} ${rise_sort > 0 ? '▲' : rise_sort < 0 ? '▽' : '-'}\n` +
                            `${author_num > 1 ? `${author} 等${author_num}位` : author}\n` +
                            `🔥${(popular / 10000).toFixed(1)}W`
                    }
                } else {
                    return {
                        id: comic["path_word"],
                        title: comic["name"],
                        subTitle: author,
                        cover: comic["cover"],
                        tags: tags,
                        description: comic["datetime_updated"]
                    }
                }
            }

            return {
                comics: data["results"]["list"].map(parseComic),
                maxPage: Math.max(1, Math.ceil((data["results"]["total"] || 0) / 30))
            }
        },
        optionList: [
            {
                options: [
                    "-全部",
                    "japan-日漫",
                    "korea-韩漫",
                    "west-美漫",
                    "finish-已完结"
                ],
                notShowWhen: null,
                showWhen: Object.keys(CopyManga.category_param_dict)
            },
            {
                options: [
                    "*datetime_updated-时间倒序",
                    "datetime_updated-时间正序",
                    "*popular-热度倒序",
                    "popular-热度正序",
                ],
                notShowWhen: null,
                showWhen: Object.keys(CopyManga.category_param_dict)
            },
            {
                options: [
                    "male-男频",
                    "female-女频"
                ],
                notShowWhen: null,
                showWhen: ["排行"]
            },
            {
                options: [
                    "day-上升最快",
                    "week-最近7天",
                    "month-最近30天",
                    "total-總榜單"
                ],
                notShowWhen: null,
                showWhen: ["排行"]
            }
        ]
    }

    search = {
        load: async (keyword, options, page) => {
            let author;
            if (keyword.startsWith("作者:")) {
                author = keyword.substring("作者:".length).trim();
            }
            let res;
            if (author && author in this.author_path_word_dict) {
                let path_word = encodeURIComponent(this.author_path_word_dict[author]);
                res = await this.networkGet(
                    `${this.apiUrl}/api/v3/comics?limit=30&offset=${(page - 1) * 30}&ordering=-datetime_updated&author=${path_word}`,
                    this.headers
                )
            } else {
                let q_type = "";
                if (options && options[0]) {
                    q_type = options[0];
                }
                keyword = encodeURIComponent(keyword)
                let search_url = this.loadSetting('search_api') === "webAPI"
                    ? `${this.apiUrl}${CopyManga.searchApi}`
                    : `${this.apiUrl}/api/v3/search/comic`
                res = await this.networkGet(
                    `${search_url}?limit=30&offset=${(page - 1) * 30}&q=${keyword}&q_type=${q_type}`,
                    this.headers
                )
            }
            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`
            }

            let data = JSON.parse(res.body)

            function parseComic(comic) {
                if (comic["comic"] !== null && comic["comic"] !== undefined) {
                    comic = comic["comic"]
                }
                let tags = []
                if (comic["theme"] !== null && comic["theme"] !== undefined) {
                    tags = comic["theme"].map(t => t["name"])
                }
                let author = null

                if (Array.isArray(comic["author"]) && comic["author"].length > 0) {
                    author = comic["author"][0]["name"]
                }

                return {
                    id: comic["path_word"],
                    title: comic["name"],
                    subTitle: author,
                    cover: comic["cover"],
                    tags: tags,
                    description: comic["datetime_updated"]
                }
            }

            return {
                comics: data["results"]["list"].map(parseComic),
                maxPage: Math.max(1, Math.ceil((data["results"]["total"] || 0) / 30))
            }
        },
        optionList: [
            {
                type: "select",
                options: [
                    "-全部",
                    "name-名称",
                    "author-作者",
                    "local-汉化组"
                ],
                label: "搜索选项"
            }
        ]
    }

    favorites = {
        multiFolder: false,
        addOrDelFavorite: async (comicId, folderId, isAdding) => {
            let is_collect = isAdding ? 1 : 0
            let token = this.loadData("token");
            let comic_id = null;

            try {
                let reqId = await this.getReqID();
                let comicData = await this.networkGet(
                    `${this.apiUrl}/api/v3/comic2/${comicId}?in_mainland=true&request_id=${reqId}&platform=3`,
                    this.headers
                )
                if (comicData.status === 200) {
                    comic_id = JSON.parse(comicData.body).results.comic.uuid;
                } else if (comicData.status === 210) {
                    this.markApi210(comicData.body);
                }
            } catch (_) {
            }

            // Fallback to web page to extract comic uuid if App API returned 210
            if (!comic_id) {
                let pageInfo = await this.fetchWebComicPage(comicId);
                let match = pageInfo.html.match(/collect\(['"]([a-f0-9-]{20,})['"]\)/i);
                if (match && match[1]) {
                    comic_id = match[1];
                }
            }
            if (!comic_id) {
                throw "Unable to resolve comic uuid";
            }

            let res = await this.networkPost(
                `${this.apiUrl}/api/v3/member/collect/comic`,
                {
                    ...this.headers,
                    "Content-Type": "application/x-www-form-urlencoded;charset=utf-8",
                },
                `comic_id=${comic_id}&is_collect=${is_collect}&authorization=Token+${token}`
            )
            if (res.status === 401) {
                throw `Login expired`;
            }
            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`
            }
            return "ok"
        },
        loadComics: async (page, folder) => {
            let ordering = this.loadSetting('favorites_ordering') || '-datetime_updated';
            var res = await this.networkGet(
                `${this.apiUrl}/api/v3/member/collect/comics?limit=30&offset=${(page - 1) * 30}&free_type=1&ordering=${ordering}`,
                this.headers
            )

            if (res.status === 401) {
                throw `Login expired`
            }

            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`
            }

            let data = JSON.parse(res.body)

            function parseComic(comic) {
                if (comic["comic"] !== null && comic["comic"] !== undefined) {
                    comic = comic["comic"]
                }
                let tags = []
                if (comic["theme"] !== null && comic["theme"] !== undefined) {
                    tags = comic["theme"].map(t => t["name"])
                }
                let author = null

                if (Array.isArray(comic["author"]) && comic["author"].length > 0) {
                    author = comic["author"][0]["name"]
                }

                return {
                    id: comic["path_word"],
                    title: comic["name"],
                    subTitle: author,
                    cover: comic["cover"],
                    tags: tags,
                    description: comic["datetime_updated"]
                }
            }

            return {
                comics: data["results"]["list"].map(parseComic),
                maxPage: Math.max(1, Math.ceil((data["results"]["total"] || 0) / 30))
            }
        }
    }

    comic = {
        loadInfo: async (id) => {
            let channel = this.chapterChannel;
            let tryWebFallback = channel !== "app_only";
            let skipAppFirst = channel === "web_only" || (tryWebFallback && this.isApiIn210Cooldown());

            if (skipAppFirst) {
                return await this.loadInfoViaWeb(id);
            }

            try {
                let getChapters = async (id, groups) => {
                    let fetchSingle = async (id, path) => {
                        let reqId = await this.getReqID();
                        let res = await this.networkGet(
                            `${this.apiUrl}/api/v3/comic/${id}/group/${path}/chapters?limit=100&offset=0&in_mainland=true&request_id=${reqId}`,
                            this.headers
                        );
                        if (res.status === 210) {
                            this.markApi210(res.body);
                            throw `API_210: ${res.body}`;
                        }
                        if (res.status !== 200) {
                            throw `Invalid status code: ${res.status}`;
                        }
                        let data = JSON.parse(res.body);
                        let eps = new Map();
                        data.results.list.forEach((e) => {
                            eps.set(e.uuid, e.name);
                        });
                        let maxChapter = data.results.total;
                        if (maxChapter > 100) {
                            let offset = 100;
                            while (offset < maxChapter) {
                                res = await this.networkGet(
                                    `${this.apiUrl}/api/v3/comic/${id}/group/${path}/chapters?limit=100&offset=${offset}`,
                                    this.headers
                                );
                                if (res.status === 210) {
                                    this.markApi210(res.body);
                                    throw `API_210: ${res.body}`;
                                }
                                if (res.status !== 200) {
                                    throw `Invalid status code: ${res.status}`;
                                }
                                data = JSON.parse(res.body);
                                data.results.list.forEach((e) => {
                                    eps.set(e.uuid, e.name);
                                });
                                offset += 100;
                            }
                        }
                        return eps;
                    };
                    let keys = Object.keys(groups);
                    let result = {};
                    let futures = [];
                    for (let group of keys) {
                        let path = groups[group]["path_word"];
                        futures.push((async () => {
                            result[group] = await fetchSingle(id, path);
                        })());
                    }
                    await Promise.all(futures);
                    if (this.isAppVersionAfter("1.3.0")) {
                        let sortedResult = new Map();
                        for (let key of keys) {
                            let name = groups[key]["name"];
                            sortedResult.set(name, result[key]);
                        }
                        return sortedResult;
                    } else {
                        let merged = new Map();
                        for (let key of keys) {
                            for (let [k, v] of result[key]) {
                                merged.set(k, v);
                            }
                        }
                        return merged;
                    }
                };

                let getFavoriteStatus = async (id) => {
                    if (!this.loadData("token")) {
                        return false;
                    }
                    try {
                        let res = await this.networkGet(`${this.apiUrl}/api/v3/comic2/${id}/query`, this.headers);
                        if (res.status !== 200) {
                            return false;
                        }
                        return JSON.parse(res.body)?.results?.collect != null;
                    } catch (_) {
                        return false;
                    }
                };

                let reqId = await this.getReqID();
                let results = await Promise.all([
                    this.networkGet(
                        `${this.apiUrl}/api/v3/comic2/${id}?in_mainland=true&request_id=${reqId}&platform=3`,
                        this.headers
                    ),
                    getFavoriteStatus(id)
                ]);

                if (results[0].status === 210) {
                    this.markApi210(results[0].body);
                    throw `API_210: ${results[0].body}`;
                }

                if (results[0].status !== 200) {
                    throw `Invalid status code: ${results[0].status}`;
                }

                let data = JSON.parse(results[0].body).results;
                let comicData = data.comic;

                let title = comicData.name;
                let cover = comicData.cover;
                let authors = comicData.author.map(e => e.name);
                if (Object.keys(this.author_path_word_dict).length > 100) {
                    this.author_path_word_dict = {};
                }
                comicData.author.forEach(e => (this.author_path_word_dict[e.name] = e.path_word));
                let tags = comicData.theme.map(e => e?.name).filter(name => name !== undefined && name !== null);
                let updateTime = comicData.datetime_updated ? comicData.datetime_updated : "";
                let description = comicData.brief;
                let chapters = await getChapters(id, data.groups);
                let status = comicData.status.display;

                return {
                    title: title,
                    cover: cover,
                    description: description,
                    tags: {
                        "作者": authors,
                        "更新": [updateTime],
                        "标签": tags,
                        "状态": [status],
                    },
                    chapters: chapters,
                    isFavorite: results[1],
                    subId: comicData.uuid,
                    url: `${this.webBaseUrl}/comic/${id}`,
                };
            } catch (e) {
                if (tryWebFallback) {
                    console.log(`CopyManga App API loadInfo failed (${e}), falling back to web channel`);
                    return await this.loadInfoViaWeb(id);
                }
                throw e;
            }
        },
        loadEp: async (comicId, epId) => {
            let channel = this.chapterChannel;

            if (channel === "web_only") {
                return await this.loadEpViaWeb(comicId, epId);
            }

            if (channel === "app_only") {
                return await this.loadEpViaApp(comicId, epId);
            }

            if (channel === "web_first") {
                try {
                    return await this.loadEpViaWeb(comicId, epId);
                } catch (webErr) {
                    console.log(`CopyManga Web loadEp failed (${webErr}), falling back to App API`);
                    return await this.loadEpViaApp(comicId, epId);
                }
            }

            // app_first: try App API when not in 210 cooldown, otherwise go straight to Web channel
            if (this.isApiIn210Cooldown()) {
                return await this.loadEpViaWeb(comicId, epId);
            }
            try {
                return await this.loadEpViaApp(comicId, epId);
            } catch (appErr) {
                console.log(`CopyManga App loadEp failed (${appErr}), falling back to Web channel`);
                return await this.loadEpViaWeb(comicId, epId);
            }
        },
        onImageLoad: (url, comicId, epId) => {
            return {
                headers: {
                    "User-Agent": CopyManga.webUA,
                    "Referer": `${this.webBaseUrl}/`,
                }
            };
        },
        loadComments: async (comicId, subId, page, replyTo) => {
            let url = `${this.apiUrl}/api/v3/comments?comic_id=${subId}&limit=20&offset=${(page - 1) * 20}`;
            if (replyTo) {
                url = url + `&reply_id=${replyTo}&_update=true`;
            }
            let res = await this.networkGet(
                url,
                this.headers,
            );

            if (res.status !== 200) {
                if (res.status === 210) {
                    throw "210：注冊用戶一天可以發5條評論"
                }
                throw `Invalid status code: ${res.status}`;
            }

            let data = JSON.parse(res.body);

            let total = data.results.total;

            return {
                comments: data.results.list.map(e => {
                    return {
                        userName: replyTo ? `${e.user_name}  👉  ${e.parent_user_name}` : e.user_name,
                        avatar: e.user_avatar,
                        content: e.comment,
                        time: e.create_at,
                        replyCount: e.count,
                        id: e.id,
                    }
                }),
                maxPage: Math.max(1, Math.ceil((total || 0) / 20)),
            }
        },
        sendComment: async (comicId, subId, content, replyTo) => {
            let token = this.loadData("token");
            if (!token) {
                throw "未登录"
            }
            if (!replyTo) {
                replyTo = '';
            }
            let res = await this.networkPost(
                `${this.apiUrl}/api/v3/member/comment`,
                {
                    ...this.headers,
                    "Content-Type": "application/x-www-form-urlencoded;charset=utf-8",
                },
                `comic_id=${subId}&comment=${encodeURIComponent(content)}&reply_id=${replyTo}`,
            );

            if (res.status === 401) {
                throw "Login expired";
            }

            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`;
            } else {
                return "ok"
            }
        },
        loadChapterComments: async (comicId, epId, page, replyTo) => {
            let url = `${this.apiUrl}/api/v3/roasts?chapter_id=${epId}&limit=20&offset=${(page - 1) * 20}`;
            let res = await this.networkGet(
                url,
                this.headers,
            );

            if (res.status !== 200) {
                throw `Invalid status code: ${res.status}`;
            }

            let data = JSON.parse(res.body);

            let total = data.results.total;

            return {
                comments: data.results.list.map(e => {
                    return {
                        userName: e.user_name,
                        avatar: e.user_avatar,
                        content: e.comment,
                        time: e.create_at,
                        replyCount: null,
                        id: null,
                    }
                }),
                maxPage: Math.max(1, Math.ceil((total || 0) / 20)),
            }
        },
        sendChapterComment: async (comicId, epId, content, replyTo) => {
            let token = this.loadData("token");
            if (!token) {
                throw "未登录"
            }
            let res = await this.networkPost(
                `${this.apiUrl}/api/v3/member/roast`,
                {
                    ...this.headers,
                    "Content-Type": "application/x-www-form-urlencoded;charset=utf-8",
                },
                `chapter_id=${epId}&roast=${encodeURIComponent(content)}`,
            );

            if (res.status === 401) {
                throw `Login expired`;
            }

            if (res.status !== 200) {
                if (res.status === 210) {
                    throw `210:评论过于频繁或评论内容过短过长`;
                }
                throw `Invalid status code: ${res.status}`;
            } else {
                return "ok"
            }
        },
        onClickTag: (namespace, tag) => {
            if (namespace === "标签") {
                return {
                    action: 'category',
                    keyword: `${tag}`,
                    param: null,
                }
            }
            if (namespace === "作者") {
                return {
                    action: 'search',
                    keyword: `${namespace}:${tag}`,
                    param: null,
                }
            }
            throw "未支持此类Tag检索"
        },
        link: {
            domains: [
                "www.manga2026.xyz",
                "www.copy20.com",
                "www.copy5000.com",
                "www.copy4000.com",
                "www.mangacopy.com",
                "www.copymanga.site",
                "www.copymanga.tv",
            ],
            linkToId: (url) => {
                let match = url.match(/\/comic\/([^/?#]+)/);
                return match ? match[1] : null;
            }
        }
    }

    settings = {
        chapter_channel: {
            title: "章节加载通道",
            type: "select",
            options: [
                {
                    value: 'web_first',
                    text: '网页端优先 (防210限流，推荐)'
                },
                {
                    value: 'app_first',
                    text: 'App API优先 (遇210自动回退网页端)'
                },
                {
                    value: 'web_only',
                    text: '仅网页端'
                },
                {
                    value: 'app_only',
                    text: '仅App API'
                }
            ],
            default: 'web_first',
        },
        favorites_ordering: {
            title: "收藏排序方式",
            type: "select",
            options: [
                {
                    value: '-datetime_updated',
                    text: '更新时间'
                },
                {
                    value: '-datetime_modifier',
                    text: '收藏时间'
                },
                {
                    value: '-datetime_browse',
                    text: '阅读时间'
                }
            ],
            default: '-datetime_updated',
        },
        region: {
            title: "CDN线路",
            type: "select",
            options: [
                {
                    value: "1",
                    text: '大陆线路'
                },
                {
                    value: "0",
                    text: '海外线路'
                },
            ],
            default: CopyManga.defaultCopyRegion,
        },
        image_quality: {
            title: "图片质量",
            type: "select",
            options: [
                {
                    value: '800',
                    text: '低 (800)'
                },
                {
                    value: '1200',
                    text: '中 (1200)'
                },
                {
                    value: '1500',
                    text: '高 (1500)'
                }
            ],
            default: CopyManga.defaultImageQuality,
        },
        search_api: {
            title: "搜索方式",
            type: "select",
            options: [
                {
                    value: 'baseAPI',
                    text: '基础API'
                },
                {
                    value: 'webAPI',
                    text: '网页端API'
                }
            ],
            default: 'baseAPI'
        },
        base_url: {
            title: "API地址",
            type: "input",
            validator: '^(?!:\\/\\/)(?=.{1,253})([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,}$',
            default: CopyManga.defaultApiUrl,
        },
        web_domain: {
            title: "网页端域名",
            type: "input",
            validator: '^(?!:\\/\\/)(?=.{1,253})([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z]{2,}$',
            default: CopyManga.defaultWebDomain,
        },
        clear_device_info: {
            title: "重置设备与通道缓存",
            type: "callback",
            buttonText: "立即重置并刷新线路",
            callback: async () => {
                this.clearDeviceInfo();
                this._api210CooldownUntil = 0;
                this._cachedReqId = "";
                this._cachedReqIdAt = 0;
                this._webKeyCache = {};
                this.deleteData("_web_disposable_keys");
                await this.refreshAppApi();
                UI.showMessage(`已刷新: API=${this.apiUrl}, Web=${this.webDomain}, Ver=${this.appVersion}`);
            }
        },
        auto_clear_device_info: {
            title: "每次请求后自动轮换设备信息",
            type: "switch",
            default: true,
        },
    }

    isAppVersionAfter(target) {
        let current = APP.version
        let targetArr = target.split('.')
        let currentArr = current.split('.')
        for (let i = 0; i < 3; i++) {
            let curNum = parseInt(currentArr[i] || "0", 10);
            let tarNum = parseInt(targetArr[i] || "0", 10);
            if (curNum < tarNum) {
                return false
            }
            if (curNum > tarNum) {
                return true
            }
        }
        return true
    }

    async refreshSearchApi() {
        try {
            let url = `${this.webBaseUrl}/search`
            let res = await Network.get(url, { "User-Agent": CopyManga.webUA })
            if (res.status === 200 && res.body) {
                let match = res.body.match(/const\s+countApi\s*=\s*"([^"]+)"/)
                if (match && match[1]) {
                    CopyManga.searchApi = match[1]
                }
            }
        } catch (_) {
        }
    }

    async refreshAppApi() {
        try {
            const url = "https://api.copy-manga.com/api/v3/system/network2?platform=3";
            let res = await this.networkGet(url, this.headers);
            if (res.status === 200 && res.body) {
                let data = JSON.parse(res.body);
                let apiList = data?.results?.api;
                if (Array.isArray(apiList) && Array.isArray(apiList[0]) && apiList[0][0]) {
                    let host = apiList[0][0].trim();
                    this._dynamicApiUrl = host;
                    this.saveData("_dynamic_api_url", host);
                }
                let shareList = data?.results?.share;
                if (Array.isArray(shareList) && shareList[0] && !CopyManga.fallbackWebDomains.includes(shareList[0])) {
                    CopyManga.fallbackWebDomains.push(shareList[0]);
                }
            }
        } catch (_) {
        }

        // Refresh latest official Android version
        try {
            let verRes = await this.networkGet(`${this.apiUrl}/api/v3/system/appVersion/last?platform=3`, this.headers);
            if (verRes.status === 200 && verRes.body) {
                let verData = JSON.parse(verRes.body);
                let ver = verData?.results?.android?.version;
                if (ver && /^\d+\.\d+\.\d+$/.test(ver)) {
                    this._appVersion = ver;
                    this.saveData("_app_version", ver);
                }
            }
        } catch (_) {
        }

        // Refresh active web domain from system notice
        try {
            let cfgRes = await this.networkGet(`${this.apiUrl}/api/v3/system/config/2000/1`, this.headers);
            if (cfgRes.status === 200 && cfgRes.body) {
                let cfgData = JSON.parse(cfgRes.body);
                let codeHtml = cfgData?.results?.code || "";
                let mWeb = codeHtml.match(/(?:www\.)?[a-zA-Z0-9-]+\.(?:xyz|com|site|tv|org|net)/i);
                if (mWeb && mWeb[0]) {
                    let webHost = mWeb[0].trim();
                    this._dynamicWebDomain = webHost;
                    this.saveData("_dynamic_web_domain", webHost);
                }
            }
        } catch (_) {
        }
    }
}
