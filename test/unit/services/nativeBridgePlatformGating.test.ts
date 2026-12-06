// @vitest-environment jsdom

import { afterEach, describe, expect, it, vi } from 'vitest';

// test/unit/services/nativeBridgePlatformGating.test.ts
// The iOS shell keeps the same plugin name (FoliaNative) and method set as the Android one, so
// the two install entries differ only in the platform they accept. Installing the wrong one
// leaves the page talking to a plugin API that shell does not have — or, worse, runs the Android
// playback wiring on iOS. These cases pin both directions plus the Android path that must keep
// working (nothing here may turn the Android install into a no-op).

type CapacitorStub = { getPlatform?: () => string; isNativePlatform?: () => boolean; Plugins?: unknown };

// No `updatePlaybackState`: that is what tells installNativeBridge the shell can take lock-screen
// control. Leaving it out keeps this test away from the store subscriptions the playback bridge
// sets up, while still exercising the cookie / fetch / message shims.
const shell = (platform: string): CapacitorStub => ({
    getPlatform: () => platform,
    isNativePlatform: () => true,
    Plugins: {
        FoliaNative: {
            cookiesGetAll: vi.fn(),
            cookiesGetBatch: vi.fn(),
            cookiesGet: vi.fn(),
            cookiesSet: vi.fn(),
            cookiesRemove: vi.fn(),
            cookiesRemoveBatch: vi.fn(),
            httpRequest: vi.fn(),
        },
    },
});

const testWindow = window as unknown as { Capacitor?: CapacitorStub; chrome?: unknown };
const originalFetch = window.fetch;

afterEach(() => {
    window.fetch = originalFetch;
    delete testWindow.Capacitor;
    delete (globalThis as unknown as { chrome?: unknown }).chrome;
});

describe('native bridge install gating', () => {
    it('the Android entry is a no-op inside the iOS shell', async () => {
        testWindow.Capacitor = shell('ios');
        const { installNativeAndroidBridge } = await import('@/services/nativeAndroidBridge');

        await installNativeAndroidBridge();

        expect(window.fetch).toBe(originalFetch);
        expect(testWindow.chrome).toBeUndefined();
    });

    it('the iOS entry is a no-op inside the Android shell', async () => {
        testWindow.Capacitor = shell('android');
        const { installNativeIOSBridge } = await import('@/services/nativeAndroidBridge');

        await installNativeIOSBridge();

        expect(window.fetch).toBe(originalFetch);
        expect(testWindow.chrome).toBeUndefined();
    });

    it('neither entry installs without a native shell', async () => {
        const { installNativeAndroidBridge, installNativeIOSBridge } = await import('@/services/nativeAndroidBridge');

        await installNativeAndroidBridge();
        await installNativeIOSBridge();

        expect(window.fetch).toBe(originalFetch);
        expect(testWindow.chrome).toBeUndefined();
    });

    it('the Android entry does install inside the Android shell', async () => {
        testWindow.Capacitor = shell('android');
        const { installNativeAndroidBridge } = await import('@/services/nativeAndroidBridge');

        await installNativeAndroidBridge();

        expect(window.fetch).not.toBe(originalFetch);
        const chrome = (globalThis as unknown as { chrome?: { runtime?: { id?: string } } }).chrome;
        expect(chrome?.runtime?.id).toBe('folia-native-android');
    });
});
