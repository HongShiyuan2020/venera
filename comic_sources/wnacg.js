class Wnacg extends ComicSource {

    name = "紳士漫畫"

    key = "wnacg"

    version = "1.1.0"

    minAppVersion = "1.0.0"

    url = "https://raw.githubusercontent.com/HongShiyuan2020/venera/master/comic_sources/wnacg.js"

    static releasePages = [
        "https://wn01.link/",
        "https://wnacglink.com/",
        "https://wnacglink.net/",
    ]

    static fallbackDomains = [
        "www.wncomics.shop",
        "www.wngallery.shop",
        "www.pagewn.shop",
        "www.wncomic.shop",
        "wnacg.com",
    ]

    static webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    static domains = []

    _activeDomain = null

    static sanitizeDomain(raw) {
        if (!raw || typeof raw !== "string") return "";
        let s = raw.trim();
        s = s.replace(/^https?:\/\//i, "");
        s = s.split("/")[0].split("?")[0].split("#")[0];
        return s.trim().toLowerCase();
    }

    static isValidSiteDomain(domain) {
        if (!domain || !domain.includes(".")) return false;
        const blocked = [
            "wn01.link",
            "wnacglink.com",
            "wnacglink.net",
            "google.cn",
            "google.com",
            "gmail.com",
            "cdn-cgi",
            "t.me",
            "telegram.org",
            "kestrelsync.com",
            "cloudflare.com",
            "wnbbs.cc",
        ];
        for (let b of blocked) {
            if (domain === b || domain.endsWith("." + b) || domain.includes(b)) {
                return false;
            }
        }
        return /^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$/i.test(domain);
    }

    getDomains() {
        if (Wnacg.domains.length === 0) {
            let cached = this.loadData("cached_domains");
            if (Array.isArray(cached) && cached.length > 0) {
                Wnacg.domains = cached;
            }
        }
        return Wnacg.domains.length > 0 ? Wnacg.domains : Wnacg.fallbackDomains;
    }

    getCandidateDomains() {
        let candidates = [];
        let add = (d) => {
            let clean = Wnacg.sanitizeDomain(d);
            if (clean && !candidates.includes(clean)) {
                candidates.push(clean);
            }
        };
        if (this._activeDomain) add(this._activeDomain);
        let preferred = this.loadData("active_domain");
        if (preferred) add(preferred);
        for (let d of this.getDomains()) add(d);
        for (let d of Wnacg.fallbackDomains) add(d);
        return candidates;
    }

    get baseUrl() {
        let selection;
        try {
            selection = this.loadSetting('domainSelection');
        } catch (_) {
            selection = 'auto';
        }
        if (selection === undefined || selection === null || selection === '' || selection === 'auto') {
            let candidates = this.getCandidateDomains();
            return `https://${candidates[0]}`;
        }

        let selNum = parseInt(selection, 10);
        if (selNum === 0) {
            let domain0 = Wnacg.sanitizeDomain(this.loadSetting('domain0'));
            if (!domain0) {
                throw 'Custom domain is not set';
            }
            return `https://${domain0}`;
        }

        let domains = this.getDomains();
        let index = selNum - 1;
        if (index >= 0 && index < domains.length) {
            return `https://${domains[index]}`;
        }
        // Gracefully fall back instead of hard-failing when domain list count changes
        return `https://${this.getCandidateDomains()[0]}`;
    }

    normalizeUrl(rawUrl, originBase) {
        if (!rawUrl || typeof rawUrl !== "string") return "";
        let u = rawUrl.trim().replace(/\\+/g, "");
        if (/^https?:\/\//i.test(u)) {
            return u;
        }
        if (u.startsWith("//")) {
            return "https://" + u.replace(/^\/+/, "");
        }
        if (u.startsWith("/")) {
            return `${originBase || this.baseUrl}${u}`;
        }
        return `${originBase || this.baseUrl}/${u}`;
    }

    overwriteDomains(domains) {
        if (Array.isArray(domains) && domains.length > 0) {
            Wnacg.domains = domains;
            this.saveData("cached_domains", domains);
            if (!this._activeDomain || !domains.includes(this._activeDomain)) {
                this._activeDomain = domains[0];
                this.saveData("active_domain", domains[0]);
            }
        }
    }

    async requestWithFailover(pathAndQuery, method = "GET", headers = {}, data = null) {
        let selection;
        try {
            selection = this.loadSetting('domainSelection');
        } catch (_) {
            selection = 'auto';
        }
        let isAuto = selection === undefined || selection === null || selection === '' || selection === 'auto';

        let domainsToTry = isAuto
            ? this.getCandidateDomains()
            : [Wnacg.sanitizeDomain(this.baseUrl)];

        let lastErr = null;
        let lastRes = null;

        for (let domain of domainsToTry) {
            let origin = `https://${domain}`;
            let url = pathAndQuery.startsWith("http") ? pathAndQuery : `${origin}${pathAndQuery}`;
            let reqHeaders = {
                "User-Agent": Wnacg.webUA,
                "Referer": `${origin}/`,
                ...headers,
            };
            try {
                let res = method === "POST"
                    ? await Network.post(url, reqHeaders, data)
                    : await Network.get(url, reqHeaders);
                if (res.status === 200) {
                    if (isAuto && this._activeDomain !== domain) {
                        this._activeDomain = domain;
                        this.saveData("active_domain", domain);
                    }
                    return { res, origin };
                }
                lastRes = res;
                lastErr = `Invalid Status Code ${res.status}`;
                // Only fail over on likely domain-level errors (403/404/5xx)
                if (!isAuto || (res.status < 500 && res.status !== 403 && res.status !== 404)) {
                    return { res, origin };
                }
            } catch (e) {
                lastErr = e;
                if (!isAuto) {
                    throw e;
                }
            }
        }

        if (lastRes) {
            return { res: lastRes, origin: this.baseUrl };
        }
        throw lastErr || "All WNACG domains failed";
    }

    account = {
        login: async (account, pwd) => {
            let { res } = await this.requestWithFailover(
                `/users-check_login.html`,
                "POST",
                {
                    'content-type': 'application/x-www-form-urlencoded'
                },
                `login_name=${encodeURIComponent(account)}&login_pass=${encodeURIComponent(pwd)}`
            )
            if (res.status !== 200) {
                throw 'Login failed'
            }
            let json = JSON.parse(res.body)
            if (json['html'] && json['html'].includes('登錄成功')) {
                return 'ok'
            }
            throw 'Login failed'
        },

        logout: () => {
            Network.deleteCookies(this.baseUrl)
        },

        registerWebsite: null
    }

    async init() {
        // Hydrate persisted domains immediately so startup requests never fail
        this.getDomains();
        let active = this.loadData("active_domain");
        if (active) this._activeDomain = active;

        let shouldRefresh = true;
        try {
            shouldRefresh = this.loadSetting('refreshDomainsOnStart') !== false;
        } catch (_) {
            shouldRefresh = true;
        }
        if (shouldRefresh) {
            await this.refreshDomains(false);
        }
    }

    extractDomainsFromReleasePage(html) {
        let domains = [];
        let seen = new Set();
        let addUrlOrDomain = (raw) => {
            let d = Wnacg.sanitizeDomain(raw);
            if (d && Wnacg.isValidSiteDomain(d) && !seen.has(d)) {
                seen.add(d);
                domains.push(d);
            }
        };

        // 1. Parse Cloudflare Worker injected window.__INITIAL_CONFIG__ JSON (current 2026 release page format)
        let initCfgMatch = html.match(/window\.__INITIAL_CONFIG__\s*=\s*(\{[\s\S]*?\})\s*;/);
        if (initCfgMatch && initCfgMatch[1]) {
            try {
                let cfg = JSON.parse(initCfgMatch[1]);
                if (Array.isArray(cfg.sites)) {
                    for (let site of cfg.sites) {
                        if (site && site.url) {
                            addUrlOrDomain(site.url);
                        }
                    }
                }
            } catch (_) {
            }
        }

        // 2. Fallback: parse DEFAULT_CONFIG sites array in inline script
        if (domains.length === 0) {
            let sitesBlockMatch = html.match(/sites\s*:\s*\[([\s\S]*?)\]/);
            if (sitesBlockMatch && sitesBlockMatch[1]) {
                let urlMatches = sitesBlockMatch[1].matchAll(/url\s*:\s*['"](https?:\/\/[^'"]+)['"]/g);
                for (let m of urlMatches) {
                    addUrlOrDomain(m[1]);
                }
            }
        }

        // 3. Legacy fallback: parse <a href="https://..."> elements
        if (domains.length === 0) {
            let document = new HtmlDocument(html);
            try {
                let links = document.querySelectorAll("a[href]");
                for (let link of links) {
                    let href = link.attributes["href"];
                    if (!href || href === "#" || href.toLowerCase().endsWith(".apk")) continue;
                    let match = href.match(/^https?:\/\/([^\/]+)/i);
                    if (match) {
                        addUrlOrDomain(match[1]);
                    }
                }
            } finally {
                document.dispose();
            }
        }

        return domains;
    }

    /**
     * 刷新域名列表
     * @param showConfirmDialog {boolean}
     */
    async refreshDomains(showConfirmDialog) {
        let title = ""
        let message = ""
        let domains = []
        let sourcePage = ""

        for (let releaseUrl of Wnacg.releasePages) {
            try {
                let res = await Network.get(releaseUrl, { "User-Agent": Wnacg.webUA });
                if (res.status === 200 && res.body) {
                    let extracted = this.extractDomainsFromReleasePage(res.body);
                    if (extracted.length > 0) {
                        domains = extracted;
                        sourcePage = releaseUrl;
                        break;
                    }
                }
            } catch (_) {
            }

            // Also attempt /config.json on the same release origin
            try {
                let cfgUrl = releaseUrl.replace(/\/+$/, "") + "/config.json";
                let cfgRes = await Network.get(cfgUrl, { "User-Agent": Wnacg.webUA });
                if (cfgRes.status === 200 && cfgRes.body) {
                    let cfg = JSON.parse(cfgRes.body);
                    if (Array.isArray(cfg.sites)) {
                        let extracted = [];
                        for (let site of cfg.sites) {
                            let d = Wnacg.sanitizeDomain(site?.url);
                            if (d && Wnacg.isValidSiteDomain(d) && !extracted.includes(d)) {
                                extracted.push(d);
                            }
                        }
                        if (extracted.length > 0) {
                            domains = extracted;
                            sourcePage = cfgUrl;
                            break;
                        }
                    }
                }
            } catch (_) {
            }
        }

        if (domains.length > 0) {
            title = "Update Success";
            message = `Fetched (${sourcePage}): \n\n`;
        } else {
            title = "Update Failed";
            message = "Using Cached/Fallback: \n\n";
            domains = this.getDomains();
        }

        for (let i = 0; i < domains.length; i++) {
            message = message + `URL ${i + 1}: ${domains[i]}\n`
        }
        message = message + `\n Total: ${domains.length} URLs\n\n Re-enter page to refresh`

        if (showConfirmDialog) {
            UI.showDialog(
                title,
                message,
                [
                    {
                        text: "Cancel",
                        callback: () => { }
                    },
                    {
                        text: "Apply",
                        callback: () => this.overwriteDomains(domains)
                    }
                ]
            )
        } else {
            this.overwriteDomains(domains)
        }
    }

    parseComic(c, originBase) {
        let link = c.querySelector("div.pic_box > a").attributes["href"];
        let id = RegExp("(?<=-aid-)[0-9]+").exec(link)[0];
        let image = c.querySelector("div.pic_box > a > img").attributes["src"];
        image = this.normalizeUrl(image, originBase);
        let name = c.querySelector("div.info > div.title > a").text.trim();
        let info = c.querySelector("div.info > div.info_col").text.trim();
        info = info.replaceAll('\n', '');
        info = info.replaceAll('\t', '');
        return new Comic({
            id: id,
            title: name,
            cover: image,
            description: info,
        })
    }

    explore = [
        {
            title: "紳士漫畫",
            type: "multiPartPage",
            load: async (page) => {
                let { res, origin } = await this.requestWithFailover("/")
                if (res.status !== 200) {
                    throw `Invalid Status Code ${res.status}`
                }
                let document = new HtmlDocument(res.body)
                try {
                    let titleBlocks = document.querySelectorAll("div.title_sort");
                    let comicBlocks = document.querySelectorAll("div.bodywrap");
                    if (titleBlocks.length !== comicBlocks.length || titleBlocks.length === 0) {
                        throw "Invalid Page"
                    }
                    let result = []
                    for (let i = 0; i < titleBlocks.length; i++) {
                        let title = titleBlocks[i].querySelector("div.title_h2").text.replaceAll(/\s+/g, '')
                        let link = titleBlocks[i].querySelector("div.r > a").attributes["href"]
                        let comics = []
                        let comicBlock = comicBlocks[i]
                        let comicElements = comicBlock.querySelectorAll("div.gallary_wrap > ul.cc > li")
                        for (let comicElement of comicElements) {
                            comics.push(this.parseComic(comicElement, origin))
                        }
                        result.push({
                            title: title,
                            comics: comics,
                            viewMore: `category:${title}@${link}`
                        })
                    }
                    return result
                } finally {
                    document.dispose()
                }
            }
        }
    ]

    category = {
        title: "紳士漫畫",
        parts: [
            {
                name: "最新",
                type: "fixed",
                categories: ["最新"],
                itemType: "category",
                categoryParams: ["/albums.html"],
                groupParam: null,
            },
            {
                name: "同人誌",
                type: "fixed",
                categories: ["同人誌", "漢化", "日語", "English", "CG畫集", "3D漫畫", "寫真Cosplay"],
                itemType: "category",
                categoryParams: [
                    "/albums-index-cate-5.html",
                    "/albums-index-cate-1.html",
                    "/albums-index-cate-12.html",
                    "/albums-index-cate-16.html",
                    "/albums-index-cate-2.html",
                    "/albums-index-cate-22.html",
                    "/albums-index-cate-3.html",
                ],
                groupParam: null,
            },
            {
                name: "單行本",
                type: "fixed",
                categories: ["單行本", "漢化", "日語", "English",],
                itemType: "category",
                categoryParams: [
                    "/albums-index-cate-6.html",
                    "/albums-index-cate-9.html",
                    "/albums-index-cate-13.html",
                    "/albums-index-cate-17.html",
                ],
                groupParam: null,
            },
            {
                name: "雜誌短篇",
                type: "fixed",
                categories: ["雜誌短篇", "漢化", "日語", "English",],
                itemType: "category",
                categoryParams: [
                    "/albums-index-cate-7.html",
                    "/albums-index-cate-10.html",
                    "/albums-index-cate-14.html",
                    "/albums-index-cate-18.html",
                ],
                groupParam: null,
            },
            {
                name: "韓漫",
                type: "fixed",
                categories: ["韓漫", "漢化", "生肉",],
                itemType: "category",
                categoryParams: [
                    "/albums-index-cate-19.html",
                    "/albums-index-cate-20.html",
                    "/albums-index-cate-21.html",
                ],
                groupParam: null,
            },
        ],
        enableRankingPage: true,
    }

    categoryComics = {
        load: async (category, param, options, page) => {
            let path = param
            if (page !== 0) {
                if (!path.includes("-")) {
                    path = path.replaceAll(".html", "-.html");
                }
                path = path.replaceAll("index", "");
                let lr = path.split("albums-");
                lr[1] = `index-page-${page}${lr[1]}`;
                path = `${lr[0]}albums-${lr[1]}`;
            }

            let { res, origin } = await this.requestWithFailover(path)
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }
            let document = new HtmlDocument(res.body)
            try {
                let comicElements = document.querySelectorAll("div.grid div.gallary_wrap > ul.cc > li")
                let comics = []
                for (let comicElement of comicElements) {
                    comics.push(this.parseComic(comicElement, origin))
                }
                let pagesLink = document.querySelectorAll("div.f_left.paginator > a");
                let pages = 1;
                if (pagesLink.length > 0) {
                    pages = Number(pagesLink[pagesLink.length - 1].text) || 1;
                }
                return {
                    comics: comics,
                    maxPage: pages,
                }
            } finally {
                document.dispose()
            }
        },
        ranking: {
            options: [
                "day-Day",
                "week-Week",
                "month-Month",
            ],
            load: async (option, page) => {
                let path = `/albums-favorite_ranking-type-${option}.html`
                if (page !== 0) {
                    path = `/albums-favorite_ranking-page-${page}-type-${option}.html`
                }

                let { res, origin } = await this.requestWithFailover(path)
                if (res.status !== 200) {
                    throw `Invalid Status Code ${res.status}`
                }

                let document = new HtmlDocument(res.body)
                try {
                    let comicElements = document.querySelectorAll("div.grid div.gallary_wrap > ul.cc > li")
                    let comics = []
                    for (let comicElement of comicElements) {
                        comics.push(this.parseComic(comicElement, origin))
                    }

                    let pagesLink = document.querySelectorAll("div.f_left.paginator > a")
                    let pages = 1
                    if (pagesLink.length > 0) {
                        pages = Number(pagesLink[pagesLink.length - 1].text) || 1
                    }

                    return {
                        comics: comics,
                        maxPage: pages,
                    }
                } finally {
                    document.dispose()
                }
            }
        }
    }

    search = {
        load: async (keyword, options, page) => {
            let path = `/search/?q=${encodeURIComponent(keyword)}&f=_all&s=create_time_DESC&syn=yes`
            if (page !== 0) {
                path += `&p=${page}`
            }
            let { res, origin } = await this.requestWithFailover(path)
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }
            let document = new HtmlDocument(res.body)
            try {
                let comicElements = document.querySelectorAll("div.grid div.gallary_wrap > ul.cc > li")
                let comics = []
                for (let comicElement of comicElements) {
                    comics.push(this.parseComic(comicElement, origin))
                }
                let totalEls = document.querySelectorAll("p.result > b");
                let total = totalEls.length > 0 ? totalEls[0].text.replaceAll(',', '') : '0';
                const comicsPerPage = 24
                let pages = Math.max(1, Math.ceil(Number(total) / comicsPerPage))
                return {
                    comics: comics,
                    maxPage: pages,
                }
            } finally {
                document.dispose()
            }
        },
    }

    favorites = {
        multiFolder: true,
        isOldToNewSort: true,
        addOrDelFavorite: async (comicId, folderId, isAdding, favoriteId) => {
            if (!isAdding) {
                let { res } = await this.requestWithFailover(`/users-fav_del-id-${favoriteId}.html?ajax=true&_t=${randomDouble(0, 1)}`)
                if (res.status !== 200) {
                    throw 'Delete failed'
                }
            } else {
                let { res } = await this.requestWithFailover(
                    `/users-save_fav-id-${comicId}.html`,
                    "POST",
                    { 'content-type': 'application/x-www-form-urlencoded' },
                    `favc_id=${folderId}`
                )
                if (res.status !== 200) {
                    throw 'Add failed'
                }
            }
            return 'ok'
        },
        loadFolders: async (comicId) => {
            let { res } = await this.requestWithFailover(`/users-addfav-id-210814.html`)
            if (res.status !== 200) {
                throw 'Load failed'
            }
            let document = new HtmlDocument(res.body)
            try {
                let data = {}
                document.querySelectorAll("option").forEach((option => {
                    if (option.attributes["value"] === "") return
                    data[option.attributes["value"]] = option.text
                }))
                return {
                    folders: data,
                    favorited: []
                }
            } finally {
                document.dispose()
            }
        },
        addFolder: async (name) => {
            let { res } = await this.requestWithFailover(
                `/users-favc_save-id.html`,
                "POST",
                { 'content-type': 'application/x-www-form-urlencoded' },
                `favc_name=${encodeURIComponent(name)}`
            )
            if (res.status !== 200) {
                throw 'Add failed'
            }
            return 'ok'
        },
        deleteFolder: async (folderId) => {
            let { res } = await this.requestWithFailover(`/users-favclass_del-id-${folderId}.html?ajax=true&_t=${randomDouble(0, 1)}`)
            if (res.status !== 200) {
                throw 'Delete failed'
            }
            return 'ok'
        },
        loadComics: async (page, folder) => {
            let path = `/users-users_fav-page-${page}-c-${folder}.html`
            let { res, origin } = await this.requestWithFailover(path)
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }
            let document = new HtmlDocument(res.body)
            try {
                let comicBlocks = document.querySelectorAll("div.asTB")
                let comics = comicBlocks.map((comic) => {
                    let cover = this.normalizeUrl(
                        comic.querySelector("div.asTBcell.thumb > div > img").attributes["src"],
                        origin
                    )
                    let time = comic.querySelector("div.box_cel.u_listcon > p.l_catg > span").text.replaceAll("創建時間：", "")
                    let name = comic.querySelector("div.box_cel.u_listcon > p.l_title > a").text;
                    let link = comic.querySelector("div.box_cel.u_listcon > p.l_title > a").attributes["href"];
                    let id = RegExp("(?<=-aid-)[0-9]+").exec(link)[0];
                    let delUrl = comic.querySelector("div.box_cel.u_listcon > p.alopt > a").attributes["onclick"];
                    let favoriteId = RegExp("(?<=del-id-)[0-9]+").exec(delUrl)[0];
                    return new Comic({
                        id: id,
                        title: name,
                        subtitle: time,
                        cover: cover,
                        favoriteId: favoriteId,
                    })
                })
                let pages = 1
                let pagesLink = document.querySelectorAll("div.f_left.paginator > a")
                if (pagesLink.length > 0) {
                    pages = Number(pagesLink[pagesLink.length - 1].text) || 1
                }
                return {
                    comics: comics,
                    maxPage: pages,
                }
            } finally {
                document.dispose()
            }
        }
    }

    comic = {
        loadInfo: async (id) => {
            let { res, origin } = await this.requestWithFailover(`/photos-index-page-1-aid-${id}.html?order=asc&mode=list`)
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }
            let document = new HtmlDocument(res.body)
            let title, cover, tags, description, uploader, chapters;
            try {
                title = document.querySelector("div.userwrap > h2").text.trim()
                let coverSrc = document.querySelector("div.userwrap > div.asTB > div.asTBcell.uwthumb > img").attributes["src"]
                cover = this.normalizeUrl(coverSrc, origin)
                let labels = document.querySelectorAll("div.asTBcell.uwconn > label")
                let category = labels[0] ? (labels[0].text.split("：")[1] || "").trim() : ""
                let isSeries = document.querySelector("#sr_pub") !== null
                let tagsDom = document.querySelectorAll("div.asTBcell.uwconn a.tagshow");
                tags = new Map()
                if (labels[1]) {
                    let countVal = (labels[1].text.split("：")[1] || "").trim();
                    if (countVal) tags.set(isSeries ? "章節" : "頁數", [countVal]);
                }
                if (category) {
                    tags.set("分類", [category]);
                }
                if (tagsDom.length > 0) {
                    tags.set("標籤", tagsDom.map((e) => e.text.trim()))
                }
                let descEl = document.querySelector("div.asTBcell.uwconn > p");
                description = descEl ? descEl.text.trim() : "";
                let uploaderEl = document.querySelector("div.asTBcell.uwuinfo > a > p");
                uploader = uploaderEl ? uploaderEl.text.trim() : "";

                if (isSeries) {
                    chapters = new Map()
                    let page = 1
                    let maxPage = 1
                    while (true) {
                        for (let chapter of document.querySelectorAll("a[data-chid]")) {
                            chapters.set(chapter.attributes["data-chid"], chapter.text.trim())
                        }
                        for (let link of document.querySelectorAll("div.f_left.paginator a[href]")) {
                            let match = link.attributes["href"].match(/-page-(\d+)-/)
                            if (match) maxPage = Math.max(maxPage, Number(match[1]))
                        }
                        if (page >= maxPage) break
                        page++
                        document.dispose()
                        document = null
                        let chapterResp = await this.requestWithFailover(`/photos-index-page-${page}-aid-${id}.html?order=asc&mode=list`)
                        if (chapterResp.res.status !== 200) {
                            throw `Invalid Status Code ${chapterResp.res.status}`
                        }
                        document = new HtmlDocument(chapterResp.res.body)
                    }
                    if (chapters.size === 0) throw 'Invalid chapter directory'
                }
            } finally {
                if (document) document.dispose()
            }

            return new ComicDetails({
                id: id,
                title: title,
                cover: cover,
                chapters: chapters,
                tags: tags,
                description: description,
                uploader: uploader,
                url: `${origin}/photos-index-aid-${id}.html`,
            })
        },

        loadThumbnails: async (id, next) => {
            next = next || '1'
            let { res, origin } = await this.requestWithFailover(`/photos-index-page-${next}-aid-${id}.html`);
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }
            let document = new HtmlDocument(res.body)
            try {
                if (document.querySelector("#sr_pub")) {
                    return { thumbnails: [], next: null }
                }
                let thumbnails = document.querySelectorAll("div.pic_box.tb > a > img").map((e) => {
                    return this.normalizeUrl(e.attributes["src"], origin)
                })
                next = (Number(next) + 1).toString()
                let paginator = document.querySelector("div.f_left.paginator")
                let pagesLink = paginator ? paginator.children : []
                if (pagesLink.length === 0 || pagesLink[pagesLink.length - 1].classNames.includes("thispage")) {
                    next = null
                }
                return {
                    thumbnails: thumbnails,
                    next: next
                }
            } finally {
                document.dispose()
            }
        },

        loadEp: async (comicId, epId) => {
            let { res, origin } = await this.requestWithFailover(`/photos-gallery-aid-${epId || comicId}.html`)
            if (res.status !== 200) {
                throw `Invalid Status Code ${res.status}`
            }

            let body = res.body;
            let rawUrls = [];

            // Primary extraction: match imglist items (handles both escaped \" and normal quotes)
            const imglistRegex = /url\s*:\s*(?:fast_img_host\s*\+\s*)?\\?"([^"\\]+(?:\\\/[^"\\]*)*)\\?"/g;
            for (let match of body.matchAll(imglistRegex)) {
                let candidate = match[1].replace(/\\\//g, "/").replace(/\\+$/, "");
                if (candidate) {
                    rawUrls.push(candidate);
                }
            }

            // Secondary fallback if page format changes
            if (rawUrls.length === 0) {
                const fallbackRegex = /\/\/[^"\\\s]+\/[^"\\\s]+\.[^"\\\s]+/g;
                for (let match of body.matchAll(fallbackRegex)) {
                    rawUrls.push(match[0]);
                }
            }

            let normalized = rawUrls.map((u) => this.normalizeUrl(u, origin));
            // Filter out WNACG's trailing bookmark reminder image if real comic pages exist
            let filtered = normalized.filter((u) => !u.includes("/themes/weitu/images/bg/shoucang"));
            let finalImages = filtered.length > 0 ? filtered : normalized;

            if (finalImages.length === 0) {
                throw "No images found in gallery";
            }

            return {
                images: finalImages
            }
        },

        onImageLoad: (url, comicId, epId) => {
            return {
                headers: {
                    "User-Agent": Wnacg.webUA,
                    "Referer": `${this.baseUrl}/`,
                }
            }
        },

        onThumbnailLoad: (url) => {
            return {
                headers: {
                    "User-Agent": Wnacg.webUA,
                    "Referer": `${this.baseUrl}/`,
                }
            }
        },

        onClickTag: (namespace, tag) => {
            return {
                action: 'search',
                keyword: tag,
            }
        },

        link: {
            domains: [
                "wnacg.com",
                "www.wnacg.com",
                "wnacg.org",
                "www.wnacg.org",
                "www.wncomics.shop",
                "www.wngallery.shop",
                "www.pagewn.shop",
                "www.wncomic.shop",
                "www.cloudwn.shop",
                "www.wnmanga.shop",
                "www.wnacg.buzz",
                "www.wnacg.site",
            ],
            linkToId: (url) => {
                let match = url.match(/-aid-(\d+)/);
                return match ? match[1] : null;
            }
        }
    }

    get settings() {
        let domains = this.getDomains();
        let domainOptions = [
            { value: 'auto', text: 'Auto (Recommended)' },
            { value: '0', text: 'Custom Domain' },
        ];
        for (let i = 0; i < domains.length; i++) {
            domainOptions.push({
                value: String(i + 1),
                text: domains[i]
            });
        }

        return {
            refreshDomains: {
                title: "Refresh Domain List",
                type: "callback",
                buttonText: "Refresh",
                callback: () => this.refreshDomains(true)
            },
            refreshDomainsOnStart: {
                title: "Refresh Domain List on Startup",
                type: "switch",
                default: true,
            },
            domainSelection: {
                title: "Domain Selection",
                type: "select",
                options: domainOptions,
                default: "auto",
            },
            domain0: {
                title: "Custom Domain",
                type: "input",
                validator: String.raw`^(https?:\/\/)?(?=.{1,253})([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}\/?$`,
                default: 'www.wncomics.shop',
            },
        }
    }

    translation = {
        'zh_CN': {
            'Refresh Domain List': '刷新域名列表',
            'Refresh': '刷新',
            'Refresh Domain List on Startup': '启动时刷新域名列表',
            'Domain Selection': '域名选择',
            'Auto (Recommended)': '自动选择可用线路 (推荐)',
            'Custom Domain': '自定义域名',
            'Custom domain is not set': '未设置自定义域名',
            'Selected domain is unavailable': '所选域名不可用，请先刷新域名列表',
            'Day': '日',
            'Week': '周',
            'Month': '月',
        },
        'zh_TW': {
            'Refresh Domain List': '刷新域名列表',
            'Refresh': '刷新',
            'Refresh Domain List on Startup': '啟動時刷新域名列表',
            'Domain Selection': '域名選擇',
            'Auto (Recommended)': '自動選擇可用線路 (推薦)',
            'Custom Domain': '自定義域名',
            'Custom domain is not set': '未設置自定義域名',
            'Selected domain is unavailable': '所選域名不可用，請先刷新域名列表',
            'Day': '日',
            'Week': '周',
            'Month': '月',
        },
    }
}
