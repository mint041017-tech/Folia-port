// test/manual/iosPerfProfile.mts
// 以 iPhone 视口（390×844）打开构建产物，量启动耗时、长任务和首页空闲时的脚本 / 布局开销。
// 用来比较改动前后，数字是 Mac 上 Chromium 的绝对值，不等同于 iPhone。
// 用法：先 `npm run build:capacitor:ios && npx vite preview --port 4173`，再 `node test/manual/runManualScript.mjs iosPerfProfile`。
// 可选环境变量：FOLIA_SUITE=grid 换首页界面，FOLIA_PHONE_FIT=1 开手机适配，FOLIA_LABEL 给这次运行起名。
import { chromium, type Page } from 'playwright';
import { installBaseState, mockNeteaseApi } from '../ui/helpers/appFixtures';
import { waitForAppMounted } from '../helpers/appState';

const BASE = process.env.FOLIA_BASE ?? 'http://127.0.0.1:4173';
const SUITE = process.env.FOLIA_SUITE ?? 'bravais';
const PHONE_FIT = process.env.FOLIA_PHONE_FIT === '1';
const LABEL = process.env.FOLIA_LABEL ?? 'run';

type Sample = Record<string, number>;

const metrics = async (page: Page): Promise<Sample> => {
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('Performance.enable');
    const { metrics: list } = await cdp.send('Performance.getMetrics') as { metrics: Array<{ name: string; value: number }> };
    await cdp.detach();
    return Object.fromEntries(list.map(m => [m.name, m.value]));
};

const pick = (before: Sample, after: Sample) => {
    const delta = (key: string) => Number(((after[key] ?? 0) - (before[key] ?? 0)).toFixed(3));
    return {
        scriptSeconds: delta('ScriptDuration'),
        taskSeconds: delta('TaskDuration'),
        layoutSeconds: delta('LayoutDuration'),
        styleSeconds: delta('RecalcStyleDuration'),
        heapMb: Number((((after.JSHeapUsedSize ?? 0)) / 1048576).toFixed(1)),
    };
};

const main = async () => {
    const browser = await chromium.launch({ channel: 'chromium', args: ['--no-sandbox'] });
    const context = await browser.newContext({
        viewport: { width: 390, height: 844 },
        deviceScaleFactor: 3,
        isMobile: true,
        hasTouch: true,
        locale: 'zh-CN',
        colorScheme: 'dark',
    });
    const page = await context.newPage();
    page.on('pageerror', (error) => console.log('[pageerror]', error.message.slice(0, 300)));
    await page.addInitScript(({ suite, phoneFit }) => {
        const w = window as unknown as Record<string, any>;
        delete w.electron;
        // 与 iosViewportAudit.mts 同一个 iOS 壳桩：每个原生调用回一个空结果。
        w.webkit = { messageHandlers: { bridge: { postMessage: (raw: string) => {
            const msg = JSON.parse(raw);
            queueMicrotask(() => w.nativeCallback({ callbackId: msg.callbackId, data: {}, success: true }));
        } } } };
        localStorage.setItem('library_suite', suite);
        localStorage.setItem('folia_android_phone_fit', phoneFit ? 'true' : 'false');
        // 计数器：动画帧回调、定时器、长任务。
        w.__perf = { raf: 0, intervals: 0, timeouts: 0, longTasks: [], longTaskMs: 0 };
        const raf = w.requestAnimationFrame.bind(w);
        // 记下每个动画帧回调是谁登记的（取调用栈里仓库内的第一帧），空闲时还在转的循环按它归类。
        w.__perf.rafCallers = {};
        w.requestAnimationFrame = (cb: FrameRequestCallback) => {
            const line = String(new Error().stack || '').split('\n').find(l => l.includes('/assets/'))?.trim().replace(/^at /, '').slice(0, 110) ?? 'unknown';
            w.__perf.rafCallers[line] = (w.__perf.rafCallers[line] ?? 0) + 1;
            return raf((t: number) => { w.__perf.raf += 1; cb(t); });
        };
        const si = w.setInterval.bind(w);
        w.setInterval = (...args: unknown[]) => { w.__perf.intervals += 1; return (si as (...a: unknown[]) => number)(...args); };
        const st = w.setTimeout.bind(w);
        w.setTimeout = (...args: unknown[]) => { w.__perf.timeouts += 1; return (st as (...a: unknown[]) => number)(...args); };
        try {
            new PerformanceObserver((list) => {
                for (const entry of list.getEntries()) {
                    w.__perf.longTasks.push(Math.round(entry.duration));
                    w.__perf.longTaskMs += entry.duration;
                }
            }).observe({ type: 'longtask', buffered: true });
        } catch { /* 不支持就算了 */ }
    }, { suite: SUITE, phoneFit: PHONE_FIT });

    await installBaseState(page, { neteaseMode: 'logged-in', navidromeEnabled: true });
    await mockNeteaseApi(page, 'logged-in');
    // 夹具在上一步装了 electron 桩；iOS 上没有 window.electron，这个脚本注册得最晚，所以最后执行。
    await page.addInitScript(() => { delete (window as unknown as { electron?: unknown }).electron; });

    const payload = { js: 0, other: 0, count: 0 };
    const files: { name: string; size: number }[] = [];
    let mounted = false;
    page.on('response', async (response) => {
        if (mounted) return;
        let size = Number(response.headers()['content-length'] ?? 0);
        if (!size) { try { size = (await response.body()).byteLength; } catch { /* 已释放 */ } }
        if (/\.js|\.css/.test(response.url())) payload.js += size; else payload.other += size;
        payload.count += 1;
        files.push({ name: response.url().replace(/^.*\/assets\//, '').replace(/^.*\//, '').slice(0, 60), size });
    });
    const started = Date.now();
    await page.goto(BASE + '/?ios-stub');
    await page.waitForSelector('#app-splash', { state: 'detached', timeout: 60_000 }).catch(() => undefined);
    await waitForAppMounted(page);
    const mountedMs = Date.now() - started;
    mounted = true;
    await page.waitForTimeout(6000);

    const startup = await page.evaluate(() => {
        const p = (window as unknown as { __perf: { raf: number; intervals: number; timeouts: number; longTasks: number[]; longTaskMs: number } }).__perf;
        return { longTasks: p.longTasks.length, longTaskMs: Math.round(p.longTaskMs), worst: p.longTasks.slice().sort((a, b) => b - a).slice(0, 5), intervals: p.intervals, timeouts: p.timeouts };
    });

    const counters = async () => page.evaluate(() => {
        const p = (window as unknown as { __perf: { raf: number; timeouts: number } }).__perf;
        return { raf: p.raf, timeouts: p.timeouts };
    });
    const before = await metrics(page);
    const c0 = await counters();
    const idleSeconds = 10;
    await page.waitForTimeout(idleSeconds * 1000);
    const after = await metrics(page);
    const c1 = await counters();

    const callers = await page.evaluate(() => Object.entries((window as unknown as { __perf: { rafCallers: Record<string, number> } }).__perf.rafCallers).sort((a, b) => b[1] - a[1]).slice(0, 4));
    // 首屏实际加载了多少脚本：只统计界面挂载前发出的请求。
    // 封面是离屏加载后交给图形渲染的，页面上没有 <img>，只能从资源计时里看请求了多大的文件。
    // 测试夹具里的接口不返回真实封面，所以这里通常是 0 个；真实封面的体积要在模拟器或真机上看。
    const covers = await page.evaluate(() => performance.getEntriesByType('resource')
        .filter((entry) => /\.(jpe?g|png|webp)|param=|cover|img/i.test(entry.name))
        .map((entry) => ({ url: entry.name.replace(/^https?:\/\/([^/]+)\//, '$1/').slice(-64), kb: Math.round((entry as PerformanceResourceTiming).decodedBodySize / 1024) }))
        .sort((a, b) => b.kb - a.kb));
    console.log(`  首页图片请求: ${covers.length} 个，共 ${covers.reduce((sum, item) => sum + item.kb, 0)} KB；最大的 4 个:`);
    for (const cover of covers.slice(0, 4)) console.log(`    ${cover.kb} KB  ${cover.url}`);
    console.log(`[${LABEL}] suite=${SUITE} phoneFit=${PHONE_FIT}`);
    console.log('  动画帧回调的登记处（按次数）:');
    for (const [line, count] of callers) console.log(`    ${count}×  ${line}`);
    for (const file of files.sort((x, y) => y.size - x.size).slice(0, 10)) console.log(`    ${(file.size / 1024).toFixed(0).padStart(5)} KB  ${file.name}`);
    console.log(`  挂载前请求: 脚本 ${(payload.js / 1048576).toFixed(2)} MB，其它 ${(payload.other / 1048576).toFixed(2)} MB，共 ${payload.count} 个`);
    console.log(`  启动到界面挂载: ${mountedMs} ms`);
    console.log(`  启动后 6 秒内: 长任务 ${startup.longTasks} 个 / ${startup.longTaskMs} ms，最长 ${JSON.stringify(startup.worst)}；新建 interval ${startup.intervals}，timeout ${startup.timeouts}`);
    console.log(`  首页空闲 ${idleSeconds} 秒: 脚本 ${pick(before, after).scriptSeconds} s，任务 ${pick(before, after).taskSeconds} s，布局 ${pick(before, after).layoutSeconds} s，样式 ${pick(before, after).styleSeconds} s`);
    console.log(`  动画帧回调 ${c1.raf - c0.raf} 次（${((c1.raf - c0.raf) / idleSeconds).toFixed(1)} 帧/秒），新建 timeout ${c1.timeouts - c0.timeouts} 个；JS 堆 ${pick(before, after).heapMb} MB`);
    await browser.close();
};

void main();
