import React from 'react';
import { hideAppSplash } from '../utils/appSplash';

// src/components/AppSplashGate.tsx
// 等 React 首帧真正提交并交给浏览器绘制后再启动遮罩/首屏交接，避免先淡出、下面还没画好。

const AppSplashGate: React.FC<{ children: React.ReactNode }> = ({ children }) => {
    React.useEffect(() => {
        let secondFrame = 0;
        const firstFrame = window.requestAnimationFrame(() => {
            secondFrame = window.requestAnimationFrame(hideAppSplash);
        });
        return () => {
            window.cancelAnimationFrame(firstFrame);
            window.cancelAnimationFrame(secondFrame);
        };
    }, []);

    return <>{children}</>;
};

export default AppSplashGate;
