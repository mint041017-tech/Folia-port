// src/services/onlineMusic/web/iosSourceFilter.ts
// iOS 壳不带的两个音源（决策 5）。安卓仍带这两个，所以排除只写在这里一份，
// 注册表本身（androidSources.ts）与模组开关逻辑保持与安卓同一份。

/** 平台短 id（sources/ 下的目录名）。 */
export const IOS_EXCLUDED_SOURCE_IDS: ReadonlySet<string> = new Set(['ytm', 'lxmusic']);
