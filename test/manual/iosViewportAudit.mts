// test/manual/iosViewportAudit.mts
// 以 iPhone 视口（390×844，触摸）打开构建产物，逐页截图并检测横向溢出 / 文字被裁切。
// 用法：先 `npx vite preview --port 4173`，再 `npx jiti test/manual/iosViewportAudit.mts [pageNames...]`
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { chromium, type Page } from 'playwright';
import {
    installBaseState,
    mockNeteaseApi,
    NAVIDROME_SERVER,
} from '../ui/helpers/appFixtures';
import { waitForAppMounted } from '../helpers/appState';

const BASE = process.env.FOLIA_BASE ?? 'http://127.0.0.1:4173';
const OUT = path.resolve('test/manual/out/ios-viewport-audit');

type OverflowHit = {
    tag: string;
    cls: string;
    text: string;
    left: number;
    right: number;
    width: number;
    reason: string;
};

const auditDom = (): OverflowHit[] => {
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const hits: OverflowHit[] = [];
    const describe = (el: Element) => {
        const cls = (el.getAttribute('class') || '').split(/\s+/).filter(Boolean).slice(0, 4).join('.');
        return `${el.tagName.toLowerCase()}${cls ? '.' + cls : ''}`;
    };
    const scrollableAncestor = (el: Element): boolean => {
        let node = el.parentElement;
        while (node && node !== document.body) {
            const style = getComputedStyle(node);
            if (/(auto|scroll|hidden|clip)/.test(style.overflowX) && node.scrollWidth > node.clientWidth + 1) return true;
            node = node.parentElement;
        }
        return false;
    };
    for (const el of Array.from(document.body.querySelectorAll('*'))) {
        const rect = el.getBoundingClientRect();
        if (rect.width === 0 || rect.height === 0) continue;
        const style = getComputedStyle(el);
        if (style.visibility === 'hidden' || style.display === 'none' || Number(style.opacity) === 0) continue;
        const text = (el.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 40);
        // 1) 盒子整体在视口右边或左边之外（不在可横向滚动容器里才算）
        if (!scrollableAncestor(el) && (rect.right > vw + 1 || rect.left < -1)) {
            // 完全在视口外且宽于视口（通常是整页容器、抽屉、sheet 背板），只记部分露出的
            if (rect.left < vw && rect.right > 0) {
                hits.push({ tag: describe(el), cls: '', text, left: Math.round(rect.left), right: Math.round(rect.right), width: Math.round(rect.width), reason: 'box-exceeds-viewport' });
            }
            continue;
        }
        // 2) 文字被裁切：有文字、不换行或 overflow hidden，内容比盒子宽
        const hasOwnText = Array.from(el.childNodes).some((n) => n.nodeType === 3 && (n.textContent || '').trim());
        if (hasOwnText && el.scrollWidth > el.clientWidth + 1 && /(hidden|clip)/.test(style.overflowX)) {
            hits.push({ tag: describe(el), cls: '', text, left: Math.round(rect.left), right: Math.round(rect.right), width: Math.round(rect.width), reason: `text-clipped(${el.scrollWidth}>${el.clientWidth})` });
        }
        // 3) 固定定位的元素超出视口
        if ((style.position === 'fixed' || style.position === 'absolute') && rect.bottom > vh + 1 && rect.top < vh && text) {
            hits.push({ tag: describe(el), cls: '', text, left: Math.round(rect.left), right: Math.round(rect.right), width: Math.round(rect.width), reason: 'extends-below-viewport' });
        }
    }
    return hits;
};

const audit = async (page: Page, name: string) => {
    const shot = path.join(OUT, `${name}.png`);
    await page.screenshot({ path: shot, fullPage: false });
    const hits = await page.evaluate(auditDom);
    const seen = new Set<string>();
    const unique = hits.filter((h) => {
        const key = h.tag + h.text + h.reason;
        if (seen.has(key)) return false;
        seen.add(key);
        return true;
    });
    console.log(`\n=== ${name}: ${unique.length} hit(s)`);
    for (const h of unique.slice(0, 15)) console.log(`  [${h.reason}] ${h.tag} left=${h.left} right=${h.right} w=${h.width} "${h.text}"`);
    return unique;
};

const listControls = async (page: Page) => {
    const items: string[] = await page.evaluate(() => {
        return Array.from(document.querySelectorAll('button,[role=button],[role=tab],a[href]'))
            .map((el) => {
                const r = el.getBoundingClientRect();
                const label = (el.getAttribute('aria-label') || el.getAttribute('title') || (el.textContent || '').trim().replace(/\s+/g, ' ')).slice(0, 30);
                return `${label}@${Math.round(r.x)},${Math.round(r.y)}`;
            })
            .filter((s) => !s.startsWith('@'))
            .slice(0, 60);
    });
    console.log('\n--- controls ---\n' + items.join('\n'));
};

const main = async () => {
    mkdirSync(OUT, { recursive: true });
    const browser = await chromium.launch({ channel: 'chromium', args: ['--no-sandbox'] });
    const context = await browser.newContext({
        viewport: { width: 390, height: 844 },
        deviceScaleFactor: 2,
        isMobile: true,
        hasTouch: true,
        locale: 'zh-CN',
        colorScheme: 'dark',
    });
    const page = await context.newPage();
    page.on('pageerror', (error) => console.log('[pageerror]', error.message));
    await installBaseState(page, { neteaseMode: 'logged-in', navidromeEnabled: true });
    await mockNeteaseApi(page, 'logged-in');
    // 测试夹具装的 electron 桩缺方法，iOS 上本来就没有 window.electron，这里抹掉以贴近真机。
    await page.addInitScript(() => {
        delete (window as unknown as { electron?: unknown }).electron;
        // 假装在 iOS 原生壳里：Capacitor 靠 webkit.messageHandlers.bridge 认平台，每个调用回一个空结果，应用才不会卡在握手。
        if (location.search.includes('ios-stub')) {
            const w = window as unknown as Record<string, any>;
            w.webkit = { messageHandlers: { bridge: { postMessage: (raw: string) => {
                const msg = JSON.parse(raw);
                queueMicrotask(() => w.nativeCallback({ callbackId: msg.callbackId, data: {}, success: true }));
            } } } };
        }
        localStorage.setItem('folia_android_phone_fit', 'true'); localStorage.setItem('library_suite', 'grid');
    });
    await page.goto(BASE + '/' + (process.env.AUDIT_IOS ? '?ios-stub' : ''));
    page.on('pageerror', (e: Error) => console.log('PAGEERROR', String(e.message).slice(0, 300)));
    await page.waitForSelector('#app-splash', { state: 'detached', timeout: 60_000 }).catch(() => undefined);
    await waitForAppMounted(page);
    await page.waitForTimeout(2500);
    console.log('ios stub:', await page.evaluate(() => `${(window as unknown as { Capacitor?: { getPlatform?: () => string } }).Capacitor?.getPlatform?.()} hash=${location.hash}`));
    console.log('general bundle has ios shell:', await page.evaluate(() => [...document.scripts].some(s => s.src.includes('config-'))));
    console.log('phone-fit attr:', await page.evaluate(() => `${document.documentElement.getAttribute('data-folia-phone-fit')} key=${localStorage.getItem('folia_android_phone_fit')} iw=${window.innerWidth} dpr=${devicePixelRatio}`));
    console.log('shell:', JSON.stringify(await page.evaluate(() => {
        const out: Array<Record<string, unknown>> = [];
        const walk = (el: Element, depth: number) => {
            const r = el.getBoundingClientRect();
            const cs = getComputedStyle(el);
            if (r.width > 0 && r.height > 0) out.push({ d: depth, tag: el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + (el.className && typeof el.className === 'string' ? '.' + el.className.split(/\s+/).slice(0, 3).join('.') : ''), x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height), pos: cs.position, ov: cs.overflowX });
            if (depth < 4) Array.from(el.children).forEach((c) => walk(c, depth + 1));
        };
        walk(document.body, 0);
        return out.slice(0, 45);
    }), null, 0));
    await audit(page, '01-home');
    await listControls(page);
    const tap = async (name: string) => {
        const target = page.getByRole('button', { name, exact: true }).first();
        await target.tap({ timeout: 8000 });
        await page.waitForTimeout(1500);
    };
    await page.getByRole('button').filter({ has: page.locator('svg.lucide-settings') }).first().tap({ timeout: 8000 }).catch(() => console.log('gear tap failed'));
    await page.waitForTimeout(1500);
    await tap('Settings sections');
    await tap('General');
    await audit(page, '04-general');
    await tap('Settings sections');
    await tap('Connections');
    await audit(page, '05-connections');
    await tap('Settings sections');
    await tap('Storage & backup');
    await audit(page, '06-storage');
    await tap('Settings sections');
    await tap('Developer');
    await audit(page, '07-developer');
    await tap('Close');
    await page.waitForTimeout(800);
    await tap('Navigation menu');
    await audit(page, '08-navmenu');
    await listControls(page);
    await tap('云KQLogin');
    await audit(page, '09-login');
    await listControls(page);
    await browser.close();
};

main().catch((error) => {
    console.error(error);
    process.exit(1);
});
