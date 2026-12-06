// src/platform/runtime.ts
// Lightweight runtime checks shared by platform-only features.

type CapacitorGlobal = {
    getPlatform?: () => string;
    isNativePlatform?: () => boolean;
};

const capacitorGlobal = (): CapacitorGlobal | undefined => {
    if (typeof window === 'undefined') return undefined;
    return (window as unknown as { Capacitor?: CapacitorGlobal }).Capacitor;
};

/**
 * True only inside the Android Capacitor shell.
 *
 * `isNativePlatform()` is true on iOS as well, so it cannot be part of the test: with it in, an
 * iOS build fell through to this and ran every Android-only feature (native bridge, MediaStore
 * scan, foreground service, mods market). The platform name is the only reliable discriminator.
 *
 * Same test as `isAndroidNativeRuntime()` in src/utils/platform.ts (that one also freezes it into
 * IS_ANDROID_WEBVIEW at module load). Keep the two in step; if they are ever merged, the live
 * check should win for anything decided after startup.
 */
export const isCapacitorAndroid = (): boolean => capacitorGlobal()?.getPlatform?.() === 'android';

/** True only inside the iOS Capacitor shell. */
export const isCapacitorIOS = (): boolean => capacitorGlobal()?.getPlatform?.() === 'ios';
