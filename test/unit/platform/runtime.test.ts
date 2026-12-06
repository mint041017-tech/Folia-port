import { afterEach, describe, expect, it, vi } from 'vitest';

// test/unit/platform/runtime.test.ts
// The platform name is the only reliable discriminator between the two Capacitor shells:
// `isNativePlatform()` is true inside the iOS shell as well, and treating that as Android made
// every Android-only feature (native bridge, MediaStore scan, foreground service, mods market)
// run on iOS. These cases lock that down.

const setCapacitor = (capacitor: unknown): void => {
    vi.stubGlobal('window', { Capacitor: capacitor });
};

afterEach(() => {
    vi.unstubAllGlobals();
});

describe('isCapacitorAndroid / isCapacitorIOS', () => {
    it('tells the two shells apart by platform name', async () => {
        const { isCapacitorAndroid, isCapacitorIOS } = await import('@/platform/runtime');

        setCapacitor({ getPlatform: () => 'android', isNativePlatform: () => true });
        expect(isCapacitorAndroid()).toBe(true);
        expect(isCapacitorIOS()).toBe(false);

        setCapacitor({ getPlatform: () => 'ios', isNativePlatform: () => true });
        expect(isCapacitorAndroid()).toBe(false);
        expect(isCapacitorIOS()).toBe(true);
    });

    it('has the analysis model bridge in both native shells and nowhere else', async () => {
        const { hasNativeAnalysisModelBridge } = await import('@/platform/runtime');

        setCapacitor({ getPlatform: () => 'android', isNativePlatform: () => true });
        expect(hasNativeAnalysisModelBridge()).toBe(true);

        setCapacitor({ getPlatform: () => 'ios', isNativePlatform: () => true });
        expect(hasNativeAnalysisModelBridge()).toBe(true);

        setCapacitor({ getPlatform: () => 'web', isNativePlatform: () => false });
        expect(hasNativeAnalysisModelBridge()).toBe(false);

        setCapacitor(undefined);
        expect(hasNativeAnalysisModelBridge()).toBe(false);
    });

    it('does not mistake the iOS shell for Android when only isNativePlatform() is available', async () => {
        const { isCapacitorAndroid, isCapacitorIOS } = await import('@/platform/runtime');

        setCapacitor({ isNativePlatform: () => true });
        expect(isCapacitorAndroid()).toBe(false);
        expect(isCapacitorIOS()).toBe(false);
    });

    it('is false in a plain browser, without Capacitor, and without a window', async () => {
        const { isCapacitorAndroid, isCapacitorIOS } = await import('@/platform/runtime');

        setCapacitor({ getPlatform: () => 'web', isNativePlatform: () => false });
        expect(isCapacitorAndroid()).toBe(false);
        expect(isCapacitorIOS()).toBe(false);

        setCapacitor(undefined);
        expect(isCapacitorAndroid()).toBe(false);
        expect(isCapacitorIOS()).toBe(false);

        vi.stubGlobal('window', undefined);
        expect(isCapacitorAndroid()).toBe(false);
        expect(isCapacitorIOS()).toBe(false);
    });
});
