// src/utils/appSplash.ts
// 控制 index.html 内联的首屏加载遮罩：React 首帧提交后，让真实界面与遮罩一起交接，
// 动画结束再从 DOM 摘掉。整个启动页仍是无依赖的 HTML/CSS，不增加启动 bundle。

const SPLASH_ELEMENT_ID = 'app-splash';
// 与 index.html 中遮罩 420ms 的 transition 保持一致，略留余量再移除。
const FADE_OUT_MS = 460;
// 正常启动下给加载动画一个可辨认的最短呈现时间；慢加载不受这个下限限制。
const MIN_VISIBLE_MS = 600;
const BOOT_STARTED_AT = typeof performance === 'undefined' ? Date.now() : performance.now();

let hideScheduled = false;
let removed = false;

// 幂等：React.StrictMode 会重复执行 effect；OBS/无 splash 入口则是空操作。
export const hideAppSplash = (): void => {
    if (hideScheduled || removed) return;
    const splash = document.getElementById(SPLASH_ELEMENT_ID);
    if (!splash) {
        document.documentElement.classList.remove('folia-app-booting');
        document.documentElement.classList.add('folia-app-ready', 'folia-app-entered');
        removed = true;
        return;
    }
    hideScheduled = true;
    const elapsed = (typeof performance === 'undefined' ? Date.now() : performance.now()) - BOOT_STARTED_AT;
    const wait = Math.max(0, MIN_VISIBLE_MS - elapsed);
    window.setTimeout(() => {
        if (removed) return;
        const root = document.documentElement;
        root.classList.remove('folia-app-booting');
        root.classList.add('folia-app-ready');
        splash.classList.add('is-hiding');
        splash.setAttribute('aria-hidden', 'true');
        window.setTimeout(() => {
            splash.remove();
            // 交接后撤销 root 的 transform：不能让 fixed AppShell 永远以它为包含块。
            document.documentElement.classList.add('folia-app-entered');
            removed = true;
        }, FADE_OUT_MS);
    }, wait);
};

// 测试与启动诊断用：不暴露内部 timer，避免外部误把遮罩留在不可交互状态。
export const isAppSplashTransitionScheduled = (): boolean => hideScheduled;
