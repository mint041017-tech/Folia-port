// 跑 test/manual 下直接用 import 的 .mts 脚本（Vite 的 SSR 加载器认得 TS 和路径别名，不用另装 tsx）。
// 用法：先起 `vite preview`（或 dev），再 `node test/manual/runManualScript.mjs <脚本名>`，例如 iosPerfProfile。
import { createServer } from 'vite';

const name = process.argv[2];
if (!name || !/^[\w-]+$/.test(name)) {
    console.error('用法: node test/manual/runManualScript.mjs <脚本名，如 iosPerfProfile>');
    process.exit(1);
}

const server = await createServer({ server: { middlewareMode: true }, appType: 'custom', logLevel: 'error' });
try {
    await server.ssrLoadModule(`/test/manual/${name}.mts`);
} finally {
    await server.close();
}
